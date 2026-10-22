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
    var aiStatus = "準備完了"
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

    init(reminders: FocusReminderService? = nil) { self.reminders = reminders ?? FocusReminderService() }

    var remainingSeconds: Int { max(0, Int(ceil(Double((active?.targetMinutes ?? 25) * 60) - elapsed))) }
    private var activityState: FoLogFocusAttributes.ContentState {
        let phase: FoLogFocusAttributes.ContentState.Phase = isResting ? .resting : awaySince != nil ? .away : isPaused ? .paused : .focusing
        let remaining = isResting ? restRemaining : remainingSeconds
        return .init(phase: phase, remainingSeconds: remaining, targetSeconds: (active?.targetMinutes ?? 25) * 60,
            countdownEnd: isResting ? Date.now.addingTimeInterval(Double(restRemaining)) : !isPaused ? Date.now.addingTimeInterval(Double(remaining)) : nil,
            awaySince: awaySince)
    }
    var sharedActivity: SharedActivity? {
        guard active != nil else { return nil }
        if isResting { return .resting }
        if isPaused { return nil }
        return SharedActivity(lastResultAt.map { elapsed - $0 < 30 } == true ? latestResult?.activity : nil)
    }
    let camera = CameraService()
    private let lfm = LFMService()
    private var clock = FocusClock()
    private var timer: Task<Void, Never>?
    private var inference: Task<Void, Never>?
    private var generation = UUID()
    private var nextSample: Double = 0
    private var restEnds: Double?
    private var targetAnnounced = false
    private var recordWithCamera = true
    private var lastResultAt: Double?
    private var thermalPaused = false
    private var recoveringCamera = false
    private var previousSignature: MotionSignature?
    private var previousSampleAt: Double?
    private var evidence = FocusEvidence()
    var isAnalyzing = false
    var lastInferenceSeconds: Double?
    static let sampleInterval: Double = 10
    private var context: ModelContext?
    private func resetEvidence() {
        previousSignature?.clear(); previousSignature = nil; previousSampleAt = nil; evidence.reset()
    }
    func attach(_ context: ModelContext) async {
        guard !attached else { return }
        attached = true
        self.context = context
        let sessions = (try? context.fetch(FetchDescriptor<FocusSession>())) ?? []
        for session in sessions where session.endedAt == nil { session.state = "interrupted"; session.endedAt = .now }
        save()
        await reminders.clearStale()
        await liveActivity.clearStale()
    }
    func start(minutes: Int, rest: Int = 5, subject: Subject = .unknown, cameraEnabled: Bool = true,
               reminderMode: FocusReminderMode = .off, liveActivityEnabled: Bool = true) async {
        guard active == nil, !isInBackground else { return }
        self.reminderMode = reminderMode
        awaySince = nil; reminders.cancel()
        let session = FocusSession(targetMinutes: minutes, breakMinutes: rest, subject: subject)
        recordWithCamera = cameraEnabled
        thermalPaused = false
        context?.insert(session); active = session; completed = nil
        clock = FocusClock(); elapsed = 0; isPaused = false; isResting = false; targetAnnounced = false
        resetEvidence(); lastInferenceSeconds = nil
        generation = UUID(); latestResult = nil; lastResultAt = nil; nextSample = 0
        let token = generation
        #if DEBUG
        let reviewing = ProcessInfo.processInfo.arguments.contains("--design-preview") && ProcessInfo.processInfo.arguments.contains("--design-focus")
        let offset: Double = reviewing ? 768 : 0
        clock.start(at: ProcessInfo.processInfo.systemUptime - offset)
        elapsed = offset; session.activeSeconds = offset
        #else
        clock.start(at: ProcessInfo.processInfo.systemUptime)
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
        let ready = cameraEnabled && AIModelChoice.current.installed ? await camera.start() : false
        guard generation == token, active?.id == session.id, !isPaused, !isResting else { camera.stop(); return }
        cameraReady = ready
        aiStatus = cameraReady ? "画像AIを準備しています…" : cameraEnabled && !AIModelChoice.current.installed ? "AI未インストール · 時間のみ記録" : "時間のみ記録"
    }
    private func tick() {
        guard let active else { return }
        let now = ProcessInfo.processInfo.systemUptime
        elapsed = clock.elapsed(at: now); active.activeSeconds = elapsed
        let tooHot = ProcessInfo.processInfo.thermalState == .serious || ProcessInfo.processInfo.thermalState == .critical
        if cameraReady && tooHot {
            camera.stop(); cameraReady = false; thermalPaused = true; generation = UUID(); lfm.cancel(); resetEvidence()
            aiStatus = "発熱のためカメラ・AI休止中 · 時間は記録中"
        }
        if thermalPaused && !tooHot && !isPaused && !isResting && !recoveringCamera {
            recoveringCamera = true
            let token = generation
            Task {
                let ready = await camera.start(); recoveringCamera = false
                guard generation == token, self.active != nil, !isPaused, !isResting else { camera.stop(); return }
                cameraReady = ready; thermalPaused = false; nextSample = elapsed
            }
        }
        if isResting, let end = restEnds {
            restRemaining = max(0, Int(ceil(end - now)))
            if restRemaining == 0 { isResting = false; isPaused = true; restEnds = nil; aiStatus = "休憩終了"; liveActivity.update(activityState) }
        }
        if Int(elapsed) % 10 == 0 { save() }
        if !isPaused && !isResting && !targetAnnounced && elapsed >= Double(active.targetMinutes * 60) {
            targetAnnounced = true; pause(); aiStatus = "目標時間に到達"
        }
        guard cameraReady, !isPaused, !isResting, elapsed >= nextSample, inference == nil else { return }
        nextSample = elapsed + Self.sampleInterval
        guard ProcessInfo.processInfo.thermalState != .serious && ProcessInfo.processInfo.thermalState != .critical else { aiStatus = "発熱のためAI休止中 · 時間は記録中"; return }
        let token = generation
        inference = Task { [weak self] in
            guard let self else { return }
            self.isAnalyzing = true
            defer {
                self.inference = nil; self.isAnalyzing = false
                // No queue or catch-up burst when a model needs longer than ten seconds.
                self.nextSample = max(self.nextSample, self.elapsed + 1)
            }
            guard var rgb = await self.camera.frame() else {
                guard self.generation == token else { return }
                self.resetEvidence(); self.aiStatus = "判定待ち"; return
            }
            defer { rgb.resetBytes(in: 0..<rgb.count) }
            guard self.generation == token, !self.isPaused, !self.isResting else { return }
            let capturedAt = self.clock.elapsed(at: ProcessInfo.processInfo.systemUptime)
            let signature = MotionSignature(rgb: rgb)
            let interval = self.previousSampleAt.map { capturedAt - $0 } ?? 0
            let motion = self.previousSignature.flatMap { signature.difference(from: $0) }
            let began = ProcessInfo.processInfo.systemUptime
            do {
                let result = try await self.lfm.classify(rgb)
                guard self.generation == token, !self.isPaused, !self.isResting, let session = self.active else { return }
                let seconds = ProcessInfo.processInfo.systemUptime - began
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
                session.activeSeconds = self.clock.elapsed(at: ProcessInfo.processInfo.systemUptime)
                session.observations.append(observation); self.latestResult = result; self.lastResultAt = capturedAt
                self.lastInferenceSeconds = seconds
                self.aiStatus = "\(decision.state.label)の推定 · \(decision.reason.label)"
                self.save()
            } catch {
                guard self.generation == token else { return }
                self.resetEvidence(); self.aiStatus = error.localizedDescription
            }
        }
    }

    func pause() {
        reminders.cancel(); awaySince = nil
        resetEvidence(); latestResult = nil; lastResultAt = nil
        clock.pause(at: ProcessInfo.processInfo.systemUptime); elapsed = clock.accumulated
        active?.activeSeconds = elapsed; aiStatus = "一時停止中"; isPaused = true; generation = UUID(); lfm.cancel(); camera.stop(); cameraReady = false
        save()
        UIApplication.shared.isIdleTimerDisabled = false
        liveActivity.update(activityState)
    }
    func resume() async {
        guard active != nil, !isInBackground, !resuming, isPaused || isResting else { return }
        resuming = true
        defer { resuming = false }
        reminders.cancel()
        awaySince = nil
        let token = generation
        isResting = false; restEnds = nil
        let tooHot = ProcessInfo.processInfo.thermalState == .serious || ProcessInfo.processInfo.thermalState == .critical
        thermalPaused = recordWithCamera && tooHot
        let ready = recordWithCamera && AIModelChoice.current.installed && !tooHot ? await camera.start() : false
        guard active != nil, generation == token, !isInBackground else { camera.stop(); return }
        cameraReady = ready
        aiStatus = cameraReady ? "画像AIを準備しています…" : thermalPaused ? "発熱のためAI休止中 · 時間は記録中" : "時間のみ記録"
        generation = UUID(); nextSample = elapsed; isPaused = false
        clock.start(at: ProcessInfo.processInfo.systemUptime)
        UIApplication.shared.isIdleTimerDisabled = true
        liveActivity.update(activityState)
    }
    func takeBreak() {
        pause(); isResting = true; isPaused = false
        restRemaining = (active?.breakMinutes ?? 5) * 60
        restEnds = ProcessInfo.processInfo.systemUptime + Double(restRemaining)
        liveActivity.update(activityState)
    }
    func finish() {
        guard let session = active else { return }
        pause(); session.endedAt = .now; session.state = "finished"
        var finalState = activityState; finalState.phase = .finished; finalState.countdownEnd = nil
        liveActivity.finish(finalState)
        completed = session; active = nil; timer?.cancel(); timer = nil; isResting = false
        UIApplication.shared.isIdleTimerDisabled = false; save()
    }
    func backgrounded() {
        let alreadyInBackground = isInBackground
        isInBackground = true
        guard !alreadyInBackground, let session = active else { return }
        // An intentional break or pause is not an escape. Keep break timing intact.
        if !isResting && (!isPaused || awaySince != nil) {
            pause()
            if remainingSeconds > 0 {
                awaySince = .now
                reminders.schedule(sessionID: session.id, remainingSeconds: remainingSeconds, mode: reminderMode)
                aiStatus = "アプリを離れたため一時停止"
                liveActivity.update(activityState)
            }
        } else {
            // Invalidate any camera startup that was awaiting permission while paused.
            generation = UUID(); camera.stop(); cameraReady = false
        }
        UIApplication.shared.isIdleTimerDisabled = false
        // Complete the small OS scheduling/update operations before suspension.
        let taskID = UIApplication.shared.beginBackgroundTask(withName: "FocusReturn")
        Task {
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
    func rate(_ value: Int?) { completed?.selfRating = value; save(); completed = nil }
    func save() { do { try context?.save() } catch { errorMessage = "記録を保存できませんでした。空き容量を確認してください。" } }
}
