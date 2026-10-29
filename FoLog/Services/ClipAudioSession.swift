import AVFoundation

// Order commands on the main actor, execute blocking audio-session work elsewhere.
@MainActor final class ClipAudioSession {
    static let shared = ClipAudioSession()
    private var sequence: UInt64 = 0
    private let worker = AudioSessionWorker()
    func activate(owner: UUID) async {
        sequence += 1
        await worker.activate(owner: owner, sequence: sequence)
    }
    func deactivate(owner: UUID) async {
        sequence += 1
        await worker.deactivate(owner: owner, sequence: sequence)
    }
}
private actor AudioSessionWorker {
    private var owner: UUID?
    private var latest: UInt64 = 0
    func activate(owner: UUID, sequence: UInt64) {
        guard sequence >= latest else { return }
        latest = sequence; self.owner = owner
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback)
        try? AVAudioSession.sharedInstance().setActive(true)
    }
    func deactivate(owner: UUID, sequence: UInt64) {
        guard self.owner == owner, sequence >= latest else { return }
        latest = sequence; self.owner = nil
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }
}
