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
         thermalState: @escaping () -> ProcessInfo.ThermalState = { ProcessInfo.processInfo.thermalState }) {
        self.reminders = reminders ?? FocusReminderService()
        self.modelIsReady = modelIsReady
        self.uptime = uptime
        self.wallClock = wallClock
        self.thermalState = thermalState
    }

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
    private var inference: Task<Void, Never>?
    private var generation = UUID()
    private var nextSample: Double = 0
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
    var isAnalyzing = false
    var lastInferenceSeconds: Double?
    static let sampleInterval: Double = 10
    private var context: ModelContext?
    private var finalizingClip: Task<Void, Never>?
    private var backgroundClipFinalization: Task<Void, Never>?
    private func resetEvidence() {
        previousSignature?.clear(); previousSignature = nil; previousSampleAt = nil; evidence.reset()
    }
    func attach(_ context: ModelContext) async {
        guard !attached else { return }
        attached = true
        self.context = context
        let descriptor = FetchDescriptor<FocusSession>(predicate: #Predicate {
            $0.endedAt == nil || $0.clipState == "creating"
        })
        let sessions = (try? context.fetch(descriptor)) ?? []
        for session in sessions {
            if session.endedAt == nil {
                session.state = "interrupted"; session.endedAt = .now
                if session.clipState == "recording" { session.clipState = "failed" }
            }
            if session.clipState == "creating" { session.clipState = "failed" }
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
               reminderMode: FocusReminderMode = .off, liveActivityEnabled: Bool = true) async {
        await finalizingClip?.value
        await backgroundClipFinalization?.value
        guard active == nil, !isInBackground else { return }
        guard modelIsReady() else {
            errorMessage = "始めるにはAIのダウンロードが必要です。"
            return
        }
        self.reminderMode = reminderMode
        awaySince = nil; reminders.cancel()
        let session = FocusSession(targetMinutes: minutes, breakMinutes: rest, subject: subject)
        session.clipState = cameraEnabled ? "recording" : nil
        recordWithCamera = cameraEnabled
        thermalPaused = false
        aiStatus = cameraEnabled ? "カメラを準備中" : "時間だけ記録"
        context?.insert(session); active = session; completed = nil
        clock = FocusClock(); elapsed = 0; isPaused = false; isResting = false; targetReached = false
        resetEvidence(); lastInferenceSeconds = nil
        generation = UUID(); latestResult = nil; lastResultAt = nil; resultIsFresh = false; nextSample = 0
        let token = generation
        #if DEBUG
        let arguments = ProcessInfo.processInfo.arguments
        let reviewing = arguments.contains("--design-preview") && arguments.contains("--design-focus")
        let offset: Double = reviewing ? (arguments.contains("--design-focus-target") ? Double(minutes * 60 - 1) : 768) : 0
        clock.start(at: uptime() - offset)
        elapsed = offset; session.activeSeconds = offset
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
    }
    private func setCameraReady(_ ready: Bool) {
        cameraReady = ready
        if ready, active?.clipState == "unavailable" { active?.clipState = "recording" }
        if recordWithCamera && !ready && !thermalPaused && active?.clipState != "failed" { active?.clipState = "unavailable" }
        aiStatus = !ready ? "時間だけ記録" : AIModelChoice.current.installed ? "AIの判定待ち" : "AIを使えません"
    }
    private func tick() {
        guard let active else { return }
        let now = uptime()
        elapsed = clock.elapsed(at: now); active.activeSeconds = elapsed
        if resultIsFresh, let lastResultAt, elapsed - lastResultAt >= 30 { resultIsFresh = false }
        if recordWithCamera && camera?.recordingFailed == true { active.clipState = "failed" }
        let tooHot = self.tooHot
        if cameraReady && tooHot {
            camera?.stop(); cameraReady = false; thermalPaused = true; generation = UUID(); lfm?.cancel(); resetEvidence()
            latestResult = nil; lastResultAt = nil; resultIsFresh = false
        }
        if thermalPaused && !tooHot && !isPaused && !isResting && !recoveringCamera {
            recoveringCamera = true
            let token = generation
            Task {
                let ready = await camera?.start() ?? false; recoveringCamera = false
                guard generation == token, self.active != nil, !isPaused, !isResting else { camera?.stop(); return }
                thermalPaused = false; setCameraReady(ready); nextSample = elapsed
            }
        }
        if isResting, let end = restEnds {
            restRemaining = max(0, Int(ceil(end.timeIntervalSince(wallClock()))))
            if restRemaining == 0 { isResting = false; isPaused = true; restEnds = nil; aiStatus = "休憩が終わりました"; liveActivity.update(activityState) }
        }
        if Int(elapsed) % 10 == 0 { save() }
        if !isPaused && !isResting && !targetReached && elapsed >= Double(active.targetMinutes * 60) {
            targetReached = true
            liveActivity.update(activityState)
        }
        guard cameraReady, AIModelChoice.current.installed, !isPaused, !isResting, elapsed >= nextSample, inference == nil else { return }
        nextSample = elapsed + Self.sampleInterval
        guard !tooHot else { return }
        let token = generation
        inference = Task { [weak self] in
            guard let self else { return }
            defer {
                self.inference = nil; self.isAnalyzing = false
                // No queue or catch-up burst when a model needs longer than ten seconds.
                self.nextSample = max(self.nextSample, self.elapsed + 1)
            }
            guard self.generation == token else { return }
            self.isAnalyzing = true
            if self.latestResult == nil { self.aiStatus = "AIで判定中" }
            guard var rgb = await self.camera?.frame() else {
                guard self.generation == token else { return }
                self.resetEvidence(); self.aiStatus = "AIの判定待ち"; return
            }
            defer { rgb.resetBytes(in: 0..<rgb.count) }
            guard self.generation == token, !self.isPaused, !self.isResting else { return }
            let capturedAt = self.clock.elapsed(at: self.uptime())
            let signature = MotionSignature(rgb: rgb)
            let interval = self.previousSampleAt.map { capturedAt - $0 } ?? 0
            let motion = self.previousSignature.flatMap { signature.difference(from: $0) }
            let began = self.uptime()
            let lfm = self.lfm ?? LFMService()
            self.lfm = lfm
            do {
                let result = try await lfm.classify(rgb)
                guard self.generation == token, !self.isPaused, !self.isResting, let session = self.active else { return }
                let seconds = self.uptime() - began
                let decision = self.evidence.evaluate(result: result, motion: motion, interval: interval, usable: signature.usable)
                // Assign only the observed interval ending at capture, at most ten seconds.
                // Never extend a result into a future interval or across pauses / slow inference.
                let start = max(self.previousSampleAt ?? capturedAt, capturedAt - Self.sampleInterval)
                let observation = DeskObservation(offset: start, result: result)
                observation.coveredUntil = capturedAt
                observation.focusStateRaw = decision.state.rawValue
                observation.focusReasonRaw = decision.reason.rawValue
                observation.motionValue = motion
                observation.inferenceDuration = seconds
                self.previousSignature?.clear(); self.previousSignature = signature; self.previousSampleAt = capturedAt
                session.activeSeconds = self.clock.elapsed(at: self.uptime())
                session.observations.append(observation); self.latestResult = result; self.lastResultAt = capturedAt; self.resultIsFresh = true
                self.lastInferenceSeconds = seconds
                self.aiStatus = "AIの推定：\(decision.state.label)"
                self.save()
            } catch {
                guard self.generation == token else { return }
                self.resetEvidence(); self.aiStatus = "AIで判定できませんでした"
            }
        }
    }

    func pause() {
        reminders.cancel(); awaySince = nil
        resetEvidence(); latestResult = nil; lastResultAt = nil; resultIsFresh = false
        clock.pause(at: uptime()); elapsed = clock.accumulated
        active?.activeSeconds = elapsed; aiStatus = ""; isPaused = true; generation = UUID(); lfm?.cancel(); camera?.stop(); cameraReady = false
        save()
        UIApplication.shared.isIdleTimerDisabled = false
        liveActivity.update(activityState)
    }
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
        generation = UUID(); nextSample = elapsed; isPaused = false
        clock.start(at: uptime())
        UIApplication.shared.isIdleTimerDisabled = true
        liveActivity.update(activityState)
    }
    func takeBreak() {
        pause(); isResting = true; isPaused = false
        restRemaining = (active?.breakMinutes ?? 5) * 60
        restEnds = wallClock().addingTimeInterval(Double(restRemaining))
        liveActivity.update(activityState)
    }
    func finish() {
        guard let session = active else { return }
        pause(); session.endedAt = .now; session.state = "finished"
        var finalState = activityState; finalState.phase = .finished; finalState.countdownEnd = nil
        liveActivity.finish(finalState)
        completed = session; active = nil; timer?.cancel(); timer = nil; isResting = false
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
        // An intentional break or pause is not an escape. Keep break timing intact.
        if !isResting && (!isPaused || awaySince != nil) {
            pause()
            if remainingSeconds > 0 {
                awaySince = .now
                reminders.schedule(sessionID: session.id, remainingSeconds: remainingSeconds, mode: reminderMode)
                liveActivity.update(activityState)
            }
        } else {
            // Invalidate any camera startup that was awaiting permission while paused.
            generation = UUID(); camera?.stop(); cameraReady = false
        }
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
    func foregrounded() {
        isInBackground = false
        reminders.cancel()
        // Reconcile a break that ended while the process was suspended.
        if active != nil { tick() }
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
