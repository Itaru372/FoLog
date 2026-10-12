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
    var aiStatus = "机を見守る準備ができています"
    var latestResult: DeskResult?
    var errorMessage: String?
    var showSetup = false
    var setupMinutes = 25
    var sharedActivity: SharedActivity? {
        guard active != nil else { return nil }
        if isResting { return .resting }
        if isPaused { return nil }
        return SharedActivity(lastResultAt.map { elapsed - $0 < 90 } == true ? latestResult?.activity : nil)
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
    private var context: ModelContext?
    func attach(_ context: ModelContext) {
        self.context = context
        let sessions = (try? context.fetch(FetchDescriptor<FocusSession>())) ?? []
        for session in sessions where session.endedAt == nil { session.state = "interrupted"; session.endedAt = .now }
        save()
    }
    func start(minutes: Int, rest: Int = 5, subject: Subject = .unknown, cameraEnabled: Bool = true) async {
        guard active == nil else { return }
        let session = FocusSession(targetMinutes: minutes, breakMinutes: rest, subject: subject)
        recordWithCamera = cameraEnabled
        thermalPaused = false
        context?.insert(session); active = session; completed = nil
        clock = FocusClock(); elapsed = 0; isPaused = false; isResting = false; targetAnnounced = false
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
        let ready = cameraEnabled && AIModelChoice.current.installed ? await camera.start() : false
        guard generation == token, active?.id == session.id, !isPaused, !isResting else { camera.stop(); return }
        cameraReady = ready
        aiStatus = cameraReady ? "画像AIを準備しています…" : cameraEnabled && !AIModelChoice.current.installed ? "設定からAIをインストールしてね。時間は記録しています" : "タイマーで記録中 · 画像の判定なし"
        timer = Task { [weak self] in
            while !Task.isCancelled {
                self?.tick()
                try? await Task.sleep(for: .seconds(1))
            }
        }
    }
    private func tick() {
        guard let active else { return }
        let now = ProcessInfo.processInfo.systemUptime
        elapsed = clock.elapsed(at: now); active.activeSeconds = elapsed
        let tooHot = ProcessInfo.processInfo.thermalState == .serious || ProcessInfo.processInfo.thermalState == .critical
        if cameraReady && tooHot {
            camera.stop(); cameraReady = false; thermalPaused = true; generation = UUID(); lfm.cancel()
            aiStatus = "iPhoneが熱いためカメラと画像AIを休止中。時間は記録しています"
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
        if !isPaused && !isResting, let last = active.observations.last { last.coveredUntil = min(elapsed, last.offset + 60) }
        if isResting, let end = restEnds {
            restRemaining = max(0, Int(ceil(end - now)))
            if restRemaining == 0 { isResting = false; isPaused = true; aiStatus = "休憩が終わりました。準備できたら再開してね" }
        }
        if Int(elapsed) % 10 == 0 { save() }
        if !isPaused && !isResting && !targetAnnounced && elapsed >= Double(active.targetMinutes * 60) {
            targetAnnounced = true; pause(); aiStatus = "目標の時間に届いたよ。続ける・休む・終えるを選べます"
        }
        guard cameraReady, !isPaused, !isResting, elapsed >= nextSample, inference == nil else { return }
        nextSample = elapsed + 60
        guard ProcessInfo.processInfo.thermalState != .serious && ProcessInfo.processInfo.thermalState != .critical else { aiStatus = "iPhoneが熱いため、画像AIを休止中。時間は記録しています"; return }
        let token = generation, offset = elapsed
        inference = Task { [weak self] in
            guard let self else { return }
            defer { self.inference = nil }
            guard var rgb = await self.camera.frame() else { self.aiStatus = "机が確認できませんでした。次の1分で再確認します"; return }
            defer { rgb.resetBytes(in: 0..<rgb.count) }
            do {
                let result = try await self.lfm.classify(rgb)
                guard self.generation == token, !self.isPaused, !self.isResting, let session = self.active else { return }
                let observation = DeskObservation(offset: offset, result: result)
                observation.coveredUntil = min(self.elapsed, offset + 60)
                session.observations.append(observation); self.latestResult = result; self.lastResultAt = offset
                self.aiStatus = result.activity == .unknown ? "この1分は判定できませんでした" : "\(result.activity.label) · \(result.subject.inferredLabel)と推定"
                self.save()
            } catch {
                guard self.generation == token else { return }
                self.aiStatus = error.localizedDescription
            }
        }
    }
    func pause() {
        latestResult = nil; lastResultAt = nil
        clock.pause(at: ProcessInfo.processInfo.systemUptime); elapsed = clock.accumulated
        active?.activeSeconds = elapsed; aiStatus = "準備できたら、また続きから。"; isPaused = true; generation = UUID(); lfm.cancel(); camera.stop(); cameraReady = false
        if let last = active?.observations.last { last.coveredUntil = min(elapsed, last.offset + 60) }
        save()
    }
    func resume() async {
        guard active != nil else { return }
        let token = generation
        isResting = false; restEnds = nil
        let tooHot = ProcessInfo.processInfo.thermalState == .serious || ProcessInfo.processInfo.thermalState == .critical
        thermalPaused = recordWithCamera && tooHot
        let ready = recordWithCamera && AIModelChoice.current.installed && !tooHot ? await camera.start() : false
        guard active != nil, generation == token else { camera.stop(); return }
        cameraReady = ready
        aiStatus = cameraReady ? "画像AIを準備しています…" : thermalPaused ? "iPhoneが熱いため画像AIはお休み中。時間は記録しています" : "タイマーで記録中 · 画像の判定なし"
        generation = UUID(); nextSample = elapsed; isPaused = false
        clock.start(at: ProcessInfo.processInfo.systemUptime)
        UIApplication.shared.isIdleTimerDisabled = true
    }
    func takeBreak() {
        pause(); isResting = true; isPaused = false
        restRemaining = (active?.breakMinutes ?? 5) * 60
        restEnds = ProcessInfo.processInfo.systemUptime + Double(restRemaining)
    }
    func finish() {
        guard let session = active else { return }
        pause(); session.endedAt = .now; session.state = "finished"
        completed = session; active = nil; timer?.cancel(); timer = nil; isResting = false
        UIApplication.shared.isIdleTimerDisabled = false; save()
    }
    func backgrounded() {
        guard active != nil else { return }
        pause(); isResting = false; restEnds = nil
        aiStatus = "アプリを離れたため一時停止しました。再開をタップしてね"
        UIApplication.shared.isIdleTimerDisabled = false
    }
    func rate(_ value: Int?) { completed?.selfRating = value; save(); completed = nil }
    func save() { do { try context?.save() } catch { errorMessage = "記録を保存できませんでした。空き容量を確認してください。" } }
}
