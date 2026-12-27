import AVFoundation

protocol AudioSessionControlling: Sendable {
    func setCategory(_ category: AVAudioSession.Category, mode: AVAudioSession.Mode, options: AVAudioSession.CategoryOptions) throws
    func setActive(_ active: Bool, options: AVAudioSession.SetActiveOptions) throws
}

struct SystemAudioSessionController: AudioSessionControlling {
    func setCategory(_ category: AVAudioSession.Category, mode: AVAudioSession.Mode, options: AVAudioSession.CategoryOptions) throws {
        try AVAudioSession.sharedInstance().setCategory(category, mode: mode, options: options)
    }

    func setActive(_ active: Bool, options: AVAudioSession.SetActiveOptions) throws {
        try AVAudioSession.sharedInstance().setActive(active, options: options)
    }
}

// Order commands on the main actor, execute blocking audio-session work elsewhere.
@MainActor final class ClipAudioSession {
    static let shared = ClipAudioSession()
    static let defaultRetryDelays: [Duration] = [
        .milliseconds(50),
        .milliseconds(100),
        .milliseconds(150),
        .milliseconds(250),
        .milliseconds(400)
    ]

    private var sequence: UInt64 = 0
    let worker: AudioSessionWorker

    init(
        controller: any AudioSessionControlling = SystemAudioSessionController(),
        retryDelays: [Duration] = ClipAudioSession.defaultRetryDelays
    ) {
        self.worker = AudioSessionWorker(controller: controller, retryDelays: retryDelays)
    }

    func prepareAmbient() async {
        sequence += 1
        await worker.prepareAmbient(sequence: sequence)
    }

    func activate(owner: UUID) async {
        sequence += 1
        await worker.activate(owner: owner, sequence: sequence)
    }

    @discardableResult
    func deactivate(owner: UUID) async -> Bool {
        sequence += 1
        return await worker.deactivate(owner: owner, sequence: sequence)
    }

    func enqueueDeactivate(owner: UUID) {
        sequence += 1
        let reserved = sequence
        Task { await worker.deactivate(owner: owner, sequence: reserved) }
    }
}

actor AudioSessionWorker {
    private static let maxRetiredOwners = 64

    private let controller: any AudioSessionControlling
    private let retryDelays: [Duration]
    private var owner: UUID?
    private var latest: UInt64 = 0
    private var isPlaybackActive = false
    private var retiredOwners: [UUID: UInt64] = [:]

    init(controller: any AudioSessionControlling, retryDelays: [Duration]) {
        self.controller = controller
        self.retryDelays = retryDelays
    }

    func prepareAmbient(sequence: UInt64) async {
        guard sequence >= latest else { return }
        latest = sequence
        if isPlaybackActive {
            _ = await deactivateActiveSession(expectedSequence: sequence, expectedOwner: owner)
            return
        }
        try? controller.setCategory(.ambient, mode: .default, options: [])
    }

    func activate(owner: UUID, sequence: UInt64) {
        if let retiredAt = retiredOwners[owner], retiredAt > sequence { return }
        guard sequence >= latest else { return }
        latest = sequence
        self.owner = owner
        isPlaybackActive = true
        try? controller.setCategory(.playback, mode: .moviePlayback, options: [])
        try? controller.setActive(true, options: [])
    }

    @discardableResult
    func deactivate(owner: UUID, sequence: UInt64) async -> Bool {
        retire(owner: owner, at: sequence)
        guard self.owner == owner, sequence >= latest else { return false }
        latest = sequence
        return await deactivateActiveSession(expectedSequence: sequence, expectedOwner: owner)
    }

    private func retire(owner: UUID, at sequence: UInt64) {
        retiredOwners[owner] = max(retiredOwners[owner] ?? 0, sequence)
        guard retiredOwners.count > Self.maxRetiredOwners else { return }
        let excess = retiredOwners.count - Self.maxRetiredOwners
        for (staleOwner, _) in retiredOwners.sorted(by: { $0.value < $1.value }).prefix(excess) {
            retiredOwners.removeValue(forKey: staleOwner)
        }
    }

    private func deactivateActiveSession(expectedSequence: UInt64, expectedOwner: UUID?) async -> Bool {
        guard isPlaybackActive else {
            try? controller.setCategory(.ambient, mode: .default, options: [])
            return true
        }
        var attempt = 0
        while true {
            guard latest == expectedSequence, owner == expectedOwner, isPlaybackActive else {
                return false
            }
            do {
                try controller.setActive(false, options: .notifyOthersOnDeactivation)
                isPlaybackActive = false
                owner = nil
                // Restore ambient only after notifying others on deactivation succeeds.
                try? controller.setCategory(.ambient, mode: .default, options: [])
                return true
            } catch let error as NSError where error.code == AVAudioSession.ErrorCode.isBusy.rawValue && attempt < retryDelays.count {
                let delay = retryDelays[attempt]
                attempt += 1
                try? await Task.sleep(for: delay)
            } catch {
                // Keep ownership and active state so a later teardown can retry deactivation.
                return false
            }
        }
    }
}
