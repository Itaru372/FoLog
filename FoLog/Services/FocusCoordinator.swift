import SwiftUI
import SwiftData

@Observable @MainActor final class FocusCoordinator {
    var active: FocusSession?
    var completed: FocusSession?
    var elapsed: Double = 0
    var isPaused = false
    var isResting = false
    var restRemaining = 0
    var cameraReady = false
    private(set) var aiStatus = "時間だけ記録"
    var latestResult: DeskResult?
    var errorMessage: String?
    var showSetup = false
    var setupMinutes = 25
    var setupSubject = Subject.unknown
    var awaySince: Date?
    let reminders: FocusReminderService
    let liveActivity = FocusLiveActivityService()
    private var reminderMode = FocusReminderMode.off
    private(set) var supportLevel = FocusSupportLevel.off
    // True while the screen of other apps is being shared with the on-device AI.
    private(set) var screenWatching = false
    private(set) var block = FocusBlock.clear
    private(set) var supportNotice: String?
    var showAppeal = false
    private var drift = DriftTracker()
    private var previousScreenAt: Double?
    @ObservationIgnored private let screen: (any ScreenSource)?
    @ObservationIgnored private let injectedShield: (any AppShield)?
    private var shield: any AppShield { injectedShield ?? ScreenTimeShield.shared }
    @ObservationIgnored private let screenJudge: (@Sendable (Data) async throws -> ScreenVerdict)?
    @ObservationIgnored private let advisor: (@Sendable ([AppealTurn], Subject) async throws -> AppealReply)?
    private let canJudgeScreen: () -> Bool
    private static let maximumScreenSpan: TimeInterval = 30
    private var isInBackground = false
    private var attached = false
    private var resuming = false
    private let modelIsReady: () -> Bool
    private let uptime: () -> TimeInterval
    private let wallClock: () -> Date
    private let thermalState: () -> ProcessInfo.ThermalState

    init(reminders: FocusReminderService? = nil,
         modelIsReady: @escaping () -> Bool = { AIModelChoice.current.installed || AIModelInstaller.allowsTestSession },
         uptime: @escaping () -> TimeInterval = { ProcessInfo.processInfo.systemUptime },
         wallClock: @escaping () -> Date = { .now },
         thermalState: @escaping () -> ProcessInfo.ThermalState = { ProcessInfo.processInfo.thermalState },
         screen: (any ScreenSource)? = nil, shield: (any AppShield)? = nil,
         canJudgeScreen: @escaping () -> Bool = { FocusCoordinator.deviceCanJudgeScreen },
         screenJudge: (@Sendable (Data) async throws -> ScreenVerdict)? = nil,
         advisor: (@Sendable ([AppealTurn], Subject) async throws -> AppealReply)? = nil) {
        self.screen = screen ?? ScreenSources.system()
        injectedShield = shield
        self.canJudgeScreen = canJudgeScreen
        self.screenJudge = screenJudge
        self.advisor = advisor
        self.reminders = reminders ?? FocusReminderService()
        self.modelIsReady = modelIsReady
        self.uptime = uptime
        self.wallClock = wallClock
        self.thermalState = thermalState
    }

    // The screen check needs the model that can run on the CPU, on a real iPhone.
    nonisolated static var deviceCanJudgeScreen: Bool {
        #if targetEnvironment(simulator)
        false
        #else
        AIModelChoice.current.runtime == .gguf && AIModelChoice.current.installed && !AIModelInstaller.allowsTestSession
        #endif
    }
    // Whether this iPhone can check the screen of other apps at all, for the settings copy.
    var screenCheckSupported: Bool { screen?.isAvailable == true && AIModelChoice.current.runtime == .gguf }
    var remainingSeconds: Int { max(0, Int(ceil(Double((active?.targetMinutes ?? 25) * 60) - elapsed))) }
    private var activityState: FoLogFocusAttributes.ContentState {
        let phase: FoLogFocusAttributes.ContentState.Phase = isResting ? .resting : awaySince != nil ? .away : isPaused ? .paused : .focusing
        let remaining = isResting ? restRemaining : remainingSeconds
        return .init(phase: phase, remainingSeconds: remaining, targetSeconds: (active?.targetMinutes ?? 25) * 60,
            countdownEnd: isResting || (!isPaused && remaining > 0) ? Date.now.addingTimeInterval(Double(remaining)) : nil,
            awaySince: awaySince)
    }
    var sharedActivity: SharedActivity? {
        guard active != nil else { return nil }
        if isResting { return .resting }
        if isPaused { return nil }
        return SharedActivity(resultIsFresh ? latestResult?.activity : nil)
    }
    @ObservationIgnored private(set) var camera: CameraService?
    @ObservationIgnored private var lfm: LFMService?
    private var clock = FocusClock()
    private var timer: Task<Void, Never>?
    @ObservationIgnored private var sampling: Task<Void, Never>?
    private var generation = UUID()
    private var restEnds: Date?
    private(set) var targetReached = false
    private var recordWithCamera = true
    @ObservationIgnored private var lastResultAt: Double?
    private var resultIsFresh = false
    private(set) var thermalPaused = false
    private var tooHot: Bool {
        let state = thermalState()
        return state == .serious || state == .critical
    }
    private var recoveringCamera = false
    private var previousSignature: MotionSignature?
    private var previousSampleAt: Double?
    private var evidence = FocusEvidence()
    private var deskGate = DeskFrameGate()
    private var screenGate = ScreenFrameGate()
    private var lastSavedBucket = 0
    @ObservationIgnored private var modelInstalledCache = AIModelChoice.current.installed
    @ObservationIgnored private var warmupTask: Task<Void, Never>?
    private static let maximumObservationSpan: TimeInterval = 10
    private var context: ModelContext?
    private var finalizingClip: Task<Void, Never>?
    private var backgroundClipFinalization: Task<Void, Never>?
    private func resetEvidence() {
        previousSignature?.clear(); previousSignature = nil; previousSampleAt = nil
        evidence.reset(); deskGate.reset(); screenGate.reset()
    }
    private func cancelSampling() {
        generation = UUID()
        sampling?.cancel()
        lfm?.cancel()
    }
    func attach(_ context: ModelContext) async {
        guard !attached else { return }
        attached = true
        self.context = context
        let activeDescriptor = FetchDescriptor<FocusSession>(predicate: #Predicate {
            $0.endedAt == nil || $0.clipState == "creating"
        })
        let recordingDescriptor = FetchDescriptor<FocusSession>(predicate: #Predicate {
            $0.clipState == "recording"
        })
        var seen: Set<UUID> = []
        let sessions = (((try? context.fetch(activeDescriptor)) ?? []) + ((try? context.fetch(recordingDescriptor)) ?? []))
            .filter { seen.insert($0.id).inserted }
        for session in sessions {
            if session.endedAt == nil {
                session.state = "interrupted"; session.endedAt = .now
                if session.clipState == "recording" { session.clipState = "failed" }
            }
            if session.clipState == "creating" || session.clipState == "recording" { session.clipState = "failed" }
        }
        if !sessions.isEmpty { save() }
        await reminders.clearStale()
        await liveActivity.clearStale()
    }
    func updateReminderPreference(_ mode: FocusReminderMode) async {
        reminderMode = mode
        reminders.cancel()
        if !AIModelInstaller.allowsTestSession { await reminders.prepare(mode: mode) }
    }
    func start(minutes: Int, rest: Int = 5, subject: Subject = .unknown, cameraEnabled: Bool = true,
               reminderMode: FocusReminderMode = .off, support: FocusSupportLevel = .off,
               liveActivityEnabled: Bool = true) async {
        await finalizingClip?.value
        await backgroundClipFinalization?.value
        guard active == nil, !isInBackground else { return }
        guard modelIsReady() else {
            errorMessage = "始めるにはAIのダウンロードが必要です。"
            return
        }
        modelInstalledCache = AIModelChoice.current.installed
        self.reminderMode = reminderMode
        supportLevel = support
        block = .clear; supportNotice = nil; showAppeal = false
        drift.reset(); previousScreenAt = nil
        awaySince = nil; reminders.cancel()
        let session = FocusSession(targetMinutes: minutes, breakMinutes: rest, subject: subject)
        session.clipState = cameraEnabled ? "recording" : nil
        recordWithCamera = cameraEnabled
        thermalPaused = false
        aiStatus = cameraEnabled ? "カメラを準備中" : "時間だけ記録"
        context?.insert(session); active = session; completed = nil
        clock = FocusClock(); elapsed = 0; isPaused = false; isResting = false; targetReached = false
        lastSavedBucket = 0
        resetEvidence()
        generation = UUID(); latestResult = nil; lastResultAt = nil; resultIsFresh = false
        let token = generation
        #if DEBUG
        let arguments = ProcessInfo.processInfo.arguments
        let reviewing = arguments.contains("--design-preview") && arguments.contains("--design-focus")
        let offset: Double = reviewing ? (arguments.contains("--design-focus-target") ? Double(minutes * 60 - 1) : 768) : 0
        clock.start(at: uptime() - offset)
        elapsed = offset; session.activeSeconds = offset
        lastSavedBucket = Int(offset) / 10
        #else
        clock.start(at: uptime())
        #endif
        UIApplication.shared.isIdleTimerDisabled = true
        save()
        liveActivity.start(sessionID: session.id, targetMinutes: minutes, state: activityState, enabled: liveActivityEnabled)
        // Start the clock before awaiting camera permission so a quick leave cannot lose the timer task.
        timer = Task { [weak self] in
            while !Task.isCancelled {
                self?.tick()
                try? await Task.sleep(for: .seconds(1))
            }
        }
        if cameraEnabled {
            #if !targetEnvironment(simulator)
            if !AIModelInstaller.allowsTestSession && AIModelChoice.current.installed {
                let lfm = self.lfm ?? LFMService()
                self.lfm = lfm
                warmupTask?.cancel()
                warmupTask = Task { try? await lfm.prepare() }
            }
            #endif
            let camera = self.camera ?? CameraService()
            self.camera = camera
            do { try await camera.beginRecording(id: session.id) }
            catch { session.clipState = "failed"; errorMessage = error.localizedDescription }
        }
        guard generation == token, active?.id == session.id, !isPaused, !isResting else { camera?.stop(); return }
        thermalPaused = cameraEnabled && tooHot
        let ready = cameraEnabled && !thermalPaused ? (await camera?.start() ?? false) : false
        guard generation == token, active?.id == session.id, !isPaused, !isResting else { camera?.stop(); return }
        setCameraReady(ready)
        await beginScreenWatch(for: session)
    }
    private func beginScreenWatch(for session: FocusSession) async {
        guard supportLevel != .off, let screen, screen.isAvailable, canJudgeScreen() else { return }
        screen.onStopped = { [weak self] in self?.screenSharingEnded() }
        let started = await screen.start()
        guard active?.id == session.id else { screen.stop(); return }
        screenWatching = started
        if !started { supportNotice = "画面の確認はオフです。FoLogを離れると記録を止めて通知します。" }
    }
    private func screenSharingEnded() {
        guard screenWatching else { return }
        screenWatching = false
        supportNotice = "画面の確認が止まりました。FoLogを離れると記録を止めます。"
        if isInBackground && !isResting { leaveUnwatched() }
        endTimedGrantWithoutScreen()
    }
    private func setCameraReady(_ ready: Bool) {
        modelInstalledCache = AIModelChoice.current.installed
        cameraReady = ready
        if ready, active?.clipState == "unavailable" { active?.clipState = "recording" }
        if recordWithCamera && !ready && !thermalPaused && active?.clipState != "failed" { active?.clipState = "unavailable" }
        aiStatus = !ready ? "時間だけ記録" : modelInstalledCache ? "AIの判定待ち" : "AIを使えません"
    }
    func tick() {
        guard let active else { return }
        let now = uptime()
        elapsed = clock.elapsed(at: now); active.activeSeconds = elapsed
        if resultIsFresh, let lastResultAt, elapsed - lastResultAt >= 30 { resultIsFresh = false }
        if recordWithCamera && camera?.recordingFailed == true { active.clipState = "failed" }
        let tooHot = self.tooHot
        if tooHot && screenWatching && isInBackground,
           previousScreenAt != nil || sampling?.isCancelled == false {
            previousScreenAt = nil
            drift.reset()
            cancelSampling()
        }
        if cameraReady && tooHot {
            camera?.stop(); cameraReady = false; thermalPaused = true; cancelSampling(); resetEvidence()
            latestResult = nil; lastResultAt = nil; resultIsFresh = false
        }
        if thermalPaused && !tooHot && !isPaused && !isResting && !recoveringCamera && !isInBackground {
            recoveringCamera = true
            let token = generation
            Task {
                await backgroundClipFinalization?.value
                let ready = await camera?.start() ?? false; recoveringCamera = false
                guard generation == token, self.active != nil, !isPaused, !isResting, !isInBackground else { camera?.stop(); return }
                thermalPaused = false; setCameraReady(ready)
            }
        }
        if isResting, let end = restEnds {
            restRemaining = max(0, Int(ceil(end.timeIntervalSince(wallClock()))))
            if restRemaining == 0 {
                isResting = false; isPaused = true; restEnds = nil; aiStatus = "休憩が終わりました"
                if block.isBlocked { shield.block() }
                liveActivity.update(activityState)
            }
        }
        if !isResting, case .granted(let until?) = block, wallClock() >= until { applyBlock(.expired) }
        let saveBucket = Int(elapsed) / 10
        if saveBucket > lastSavedBucket { lastSavedBucket = saveBucket; save() }
        if !isPaused && !isResting && !targetReached && elapsed >= Double(active.targetMinutes * 60) {
            targetReached = true
            liveActivity.update(activityState)
        }
        startSamplingIfNeeded()
    }

    private var canSample: Bool {
        cameraReady && !isPaused && !isResting && !isInBackground && !tooHot && modelInstalledCache
    }

    static func samplingInterval(processingTime: TimeInterval, minimum: TimeInterval = 10) -> TimeInterval {
        // Allow at least one second of idle time even when processing takes longer than usual.
        max(minimum, (processingTime + 1).rounded(.up))
    }

    // While FoLog is behind another app, that app's screen is judged in place of the desk.
    private var canWatch: Bool {
        screenWatching && isInBackground && active != nil && !isPaused && !isResting && !tooHot
    }

    private func startSamplingIfNeeded() {
        guard samplesAutomatically, sampling == nil, canSample || canWatch else { return }
        let token = generation
        let watching = canWatch
        sampling = Task { [weak self] in
            defer { self?.sampling = nil }
            // The sampling deadline is independent of the one-second session timer.
            while !Task.isCancelled, self?.generation == token, (watching ? self?.canWatch : self?.canSample) == true,
                  let startedAt = self?.uptime() {
                if watching { await self?.sampleScreen(generation: token) } else { await self?.sample(generation: token) }
                guard !Task.isCancelled, let finishedAt = self?.uptime() else { return }
                let processingTime = finishedAt - startedAt
                let remaining = Self.samplingInterval(processingTime: processingTime, minimum: watching ? 5 : 10) - processingTime
                try? await Task.sleep(for: .seconds(remaining))
            }
        }
    }

    // Tests drive the screen check one sample at a time.
    @ObservationIgnored var samplesAutomatically = true
    func sampleScreen() async { await sampleScreen(generation: generation) }

    private func sampleScreen(generation token: UUID) async {
        guard var rgb = await screen?.frame() else { return }
        defer { rgb.resetBytes(in: 0..<rgb.count) }
        guard generation == token, canWatch else { return }
        let capturedAt = clock.elapsed(at: uptime())
        var signature = await Task.detached(priority: .utility) {
            var snapshot = rgb
            defer { snapshot.resetBytes(in: 0..<snapshot.count) }
            return ScreenSignature(rgb: snapshot)
        }.value
        guard generation == token, canWatch else { signature.clear(); return }
        let began = uptime()
        do {
            let verdict: ScreenVerdict
            let isFresh: Bool
            if let cached = screenGate.cachedVerdict(signature: signature) {
                verdict = cached
                isFresh = false
                signature.clear()
            } else {
                if let screenJudge { verdict = try await screenJudge(rgb) }
                else {
                    let lfm = self.lfm ?? LFMService()
                    self.lfm = lfm
                    await lfm.setBackground(true)
                    verdict = try await lfm.classifyScreen(rgb)
                }
                guard generation == token, canWatch else { signature.clear(); return }
                screenGate.record(verdict, signature: signature)
                isFresh = true
            }
            guard generation == token, canWatch, let session = active else { return }
            let start = max(previousScreenAt ?? capturedAt, capturedAt - Self.maximumScreenSpan)
            let observation = DeskObservation(offset: start, screen: verdict)
            observation.coveredUntil = capturedAt
            observation.inferenceDuration = uptime() - began
            previousScreenAt = capturedAt
            session.activeSeconds = clock.elapsed(at: uptime())
            session.observations.append(observation)
            // Cached approximate matches must not extend drift or trigger restrictions.
            if isFresh { respond(to: verdict, at: capturedAt, session: session) }
            save()
        } catch {
            signature.clear()
            guard generation == token else { return }
            previousScreenAt = nil
            screenGate.reset()
        }
    }

    private func supportAction(driftSeconds: Double, nudges: Int) -> SupportAction {
        FocusSupportPolicy.action(level: supportLevel, drift: driftSeconds, nudges: nudges,
                                  canBlock: shield.ready && !block.isBlocked)
    }

    private func respond(to verdict: ScreenVerdict, at time: Double, session: FocusSession) {
        let seconds = drift.record(verdict, at: time)
        switch supportAction(driftSeconds: seconds, nudges: drift.nudgesSent) {
        case .none: break
        case .nudge: drift.markNudgeSent(); reminders.nudge(.drift, sessionID: session.id)
        case .warn: drift.markNudgeSent(); reminders.nudge(.warning, sessionID: session.id)
        case .block: applyBlock(.blocked)
        }
    }

    private func applyBlock(_ nudge: FocusNudge) {
        guard let session = active, shield.ready else { block = .clear; return }
        shield.block()
        block = .blocked
        drift.reset()
        reminders.nudge(nudge, sessionID: session.id)
    }

    private func endTimedGrantWithoutScreen() {
        guard case .granted(until: _?) = block else { return }
        // The app can suspend once sharing stops. During a break, restore the block on resume.
        if isResting {
            block = .blocked
        } else {
            applyBlock(.blocked)
        }
    }

    // The student explained why they need the phone and chose how long. `minutes` is nil for no limit.
    func grant(minutes: Int?) {
        guard active != nil, block.isBlocked else { return }
        shield.unblock()
        block = .granted(until: minutes.map { wallClock().addingTimeInterval(Double($0) * 60) })
        drift.reset()
        showAppeal = false
    }

    #if DEBUG
    // Design review shows the stopped and allowed states without Screen Time.
    func previewBlock(_ state: FocusBlock) { block = state }
    #endif

    func advise(_ turns: [AppealTurn]) async -> AppealReply {
        let subject = active?.clipSubject ?? .unknown
        do {
            if let advisor { return try await advisor(turns, subject) }
            guard canJudgeScreen() else { return ScriptedAdvisor.reply(to: turns) }
            let lfm = self.lfm ?? LFMService()
            self.lfm = lfm
            await lfm.setBackground(false)
            return try await lfm.appeal(turns, subject: subject)
        } catch {
            return AppealReply(offersTime: false, text: "うまく答えられなかった。もう一度送ってみて。")
        }
    }

    private func sample(generation token: UUID) async {
        if latestResult == nil { aiStatus = "AIで判定中" }
        guard var rgb = await camera?.frame() else {
            guard generation == token else { return }
            resetEvidence(); aiStatus = "AIの判定待ち"; return
        }
        defer { rgb.resetBytes(in: 0..<rgb.count) }
        guard generation == token, !isPaused, !isResting else { return }
        let capturedAt = clock.elapsed(at: uptime())
        let signature = MotionSignature(rgb: rgb)
        let sampleInterval = previousSampleAt.map { capturedAt - $0 } ?? 0
        let motion = previousSignature.flatMap { signature.difference(from: $0) }
        let began = uptime()
        do {
            let result: DeskResult
            let seconds: Double
            if let cached = deskGate.cachedResult(usable: signature.usable, motion: motion) {
                result = cached
                seconds = 0
            } else {
                let lfm = self.lfm ?? LFMService()
                self.lfm = lfm
                result = try await lfm.classify(rgb)
                guard generation == token, !isPaused, !isResting else { return }
                seconds = uptime() - began
                // Motion samples can be unusable even when the full image shows the activity.
                if signature.usable { deskGate.record(result) } else { deskGate.reset() }
            }
            guard generation == token, !isPaused, !isResting, let session = active else { return }
            // Slower sampling leaves gaps in the recorded evidence instead of extending coverage.
            let start = max(previousSampleAt ?? capturedAt, capturedAt - Self.maximumObservationSpan)
            let decision = evidence.evaluate(result: result, motion: motion, sampleInterval: sampleInterval,
                                             coveredSeconds: capturedAt - start, usable: signature.usable)
            let observation = DeskObservation(offset: start, result: result)
            observation.coveredUntil = capturedAt
            observation.focusStateRaw = decision.state.rawValue
            observation.focusReasonRaw = decision.reason.rawValue
            observation.motionValue = motion
            observation.inferenceDuration = seconds
            previousSignature?.clear(); previousSignature = signature; previousSampleAt = capturedAt
            session.activeSeconds = clock.elapsed(at: uptime())
            session.observations.append(observation); latestResult = result; lastResultAt = capturedAt; resultIsFresh = true
            aiStatus = "AIの推定：\(decision.state.label)"
            save()
        } catch {
            guard generation == token else { return }
            resetEvidence(); aiStatus = "AIで判定できませんでした"
        }
    }

    private func pauseSession(reapplyBlockOnBreakEnd: Bool) {
        guard active != nil else { return }
        let wasResting = isResting
        reminders.cancel(); awaySince = nil
        resetEvidence(); latestResult = nil; lastResultAt = nil; resultIsFresh = false
        clock.pause(at: uptime()); elapsed = clock.accumulated
        active?.activeSeconds = elapsed; aiStatus = ""; isResting = false; restEnds = nil; isPaused = true
        cancelSampling(); camera?.stop(); cameraReady = false
        if wasResting && reapplyBlockOnBreakEnd && block.isBlocked { shield.block() }
        save()
        UIApplication.shared.isIdleTimerDisabled = false
        liveActivity.update(activityState)
    }
    func pause() { pauseSession(reapplyBlockOnBreakEnd: true) }
    func resume() async {
        guard active != nil, !isInBackground, !resuming, isPaused || isResting else { return }
        resuming = true
        defer { resuming = false }
        let token = generation
        await backgroundClipFinalization?.value
        guard active != nil, generation == token, !isInBackground else { return }
        reminders.cancel()
        awaySince = nil
        isResting = false; restEnds = nil
        let tooHot = self.tooHot
        thermalPaused = recordWithCamera && tooHot
        let ready = recordWithCamera && !tooHot ? (await camera?.start() ?? false) : false
        guard active != nil, generation == token, !isInBackground else { camera?.stop(); return }
        setCameraReady(ready)
        generation = UUID(); isPaused = false
        if block.isBlocked { shield.block() }
        clock.start(at: uptime())
        UIApplication.shared.isIdleTimerDisabled = true
        liveActivity.update(activityState)
    }
    func takeBreak() {
        guard active != nil else { return }
        // A break is free time: the block is lifted for its length and returns with the session.
        if block.isBlocked { shield.unblock() }
        pauseSession(reapplyBlockOnBreakEnd: false); isResting = true; isPaused = false
        restRemaining = (active?.breakMinutes ?? 5) * 60
        restEnds = wallClock().addingTimeInterval(Double(restRemaining))
        liveActivity.update(activityState)
    }
    func finish() {
        guard let session = active else { return }
        pauseSession(reapplyBlockOnBreakEnd: false); session.endedAt = .now; session.state = "finished"
        // Every limit ends with the session.
        shield.unblock(); block = .clear; showAppeal = false
        screen?.stop(); screenWatching = false; supportNotice = nil
        let lfm = self.lfm
        Task { await lfm?.setBackground(false) }
        var finalState = activityState; finalState.phase = .finished; finalState.countdownEnd = nil
        liveActivity.finish(finalState)
        completed = session; active = nil; timer?.cancel(); timer = nil; isPaused = false; isResting = false
        UIApplication.shared.isIdleTimerDisabled = false; save()
        if recordWithCamera {
            session.clipState = session.clipState == "failed" ? "failed" : "creating"
            save()
            let backgroundClipFinalization = self.backgroundClipFinalization
            finalizingClip = Task {
                await backgroundClipFinalization?.value
                do {
                    if let clip = try await camera?.finishRecording() {
                        session.videoFile = clip.video; session.thumbnailFile = clip.thumbnail
                        session.videoSeconds = clip.duration; session.clipState = "ready"
                        if save() {
                            // These are only intermediate files from this session;
                            // the completed video and retained thumbnail are never removed.
                            for name in clip.discardAfterSave where name != clip.video && name != clip.thumbnail {
                                if let url = ClipFiles.url(name) { try? FileManager.default.removeItem(at: url) }
                            }
                        }
                    } else {
                        if session.clipState != "failed" { session.clipState = "unavailable" }
                        save()
                    }
                } catch { session.clipState = "failed"; save() }
            }
        }
    }
    func backgrounded() {
        let alreadyInBackground = isInBackground
        isInBackground = true
        guard !alreadyInBackground, let session = active else { return }
        // Keep the writer alive long enough to close the current segment.
        let taskID = UIApplication.shared.beginBackgroundTask(withName: "FocusReturn")
        if screenWatching && !isResting && !isPaused {
            // Using another app is part of studying. The clock runs on and the screen is judged instead of the desk.
            cancelSampling(); camera?.stop(); cameraReady = false
            resetEvidence(); latestResult = nil; lastResultAt = nil; resultIsFresh = false
            previousScreenAt = nil
        } else if !isResting && (!isPaused || awaySince != nil) {
            // An intentional break or pause is not an escape. Keep break timing intact.
            leaveUnwatched()
        } else {
            // Invalidate any camera startup that was awaiting permission while paused.
            cancelSampling(); camera?.stop(); cameraReady = false
        }
        if !screenWatching { endTimedGrantWithoutScreen() }
        UIApplication.shared.isIdleTimerDisabled = false
        let previousFinalization = backgroundClipFinalization
        let shouldSeal = recordWithCamera
        let sealing = Task {
            await previousFinalization?.value
            if shouldSeal { await camera?.sealRecordingSegment() }
        }
        backgroundClipFinalization = sealing
        // Complete the writer and small OS scheduling/update operations before suspension.
        Task {
            await sealing.value
            await reminders.waitForPendingWork()
            await liveActivity.waitForPendingWork()
            if taskID != .invalid { UIApplication.shared.endBackgroundTask(taskID) }
        }
    }
    // Without a view of the screen, time away is not study time: stop the record and remind.
    private func leaveUnwatched() {
        guard let session = active else { return }
        pause()
        if remainingSeconds > 0 {
            awaySince = .now
            reminders.schedule(sessionID: session.id, remainingSeconds: remainingSeconds, mode: reminderMode)
            liveActivity.update(activityState)
        }
    }
    // A locked iPhone shows nothing to judge, so it is treated as leaving.
    func deviceLocked() {
        guard screenWatching, isInBackground, active != nil, !isPaused, !isResting else { return }
        leaveUnwatched()
    }
    func foregrounded() {
        let wasWatching = isInBackground && screenWatching && active != nil && !isPaused && !isResting
        isInBackground = false
        reminders.cancel()
        if wasWatching {
            // Back at the desk: the camera takes over from the screen.
            cancelSampling(); previousScreenAt = nil
            drift.reset()
            UIApplication.shared.isIdleTimerDisabled = true
            let lfm = self.lfm
            Task { await lfm?.setBackground(false) }
            restartCamera()
        }
        modelInstalledCache = AIModelChoice.current.installed
        // Reconcile a break that ended while the process was suspended.
        if active != nil { tick() }
    }
    private func restartCamera() {
        guard recordWithCamera else { setCameraReady(false); return }
        guard !cameraReady, !recoveringCamera else { return }
        thermalPaused = tooHot
        guard !thermalPaused else { return }
        recoveringCamera = true
        let token = generation
        Task {
            await backgroundClipFinalization?.value
            let ready = await camera?.start() ?? false; recoveringCamera = false
            guard generation == token, active != nil, !isPaused, !isResting, !isInBackground else { camera?.stop(); return }
            setCameraReady(ready)
        }
    }
    func openFocus(sessionID: UUID) {
        guard active?.id == sessionID else { return }
        foregrounded()
    }
    @discardableResult func save() -> Bool {
        guard let context else { return false }
        do { try context.save(); return true }
        catch { errorMessage = "記録を保存できませんでした。空き容量を確認してください。"; return false }
    }
}
