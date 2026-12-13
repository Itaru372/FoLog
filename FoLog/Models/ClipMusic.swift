import Foundation

// Catalog metadata and playback positions only. This model never contains audio or a file URL.
struct AppleMusicTrack: Codable, Equatable, Hashable, Identifiable, Sendable {
    let id: String
    let title: String
    let artist: String
    let duration: Double
    var artworkURL: URL?
    var musicURL: URL?
}

struct ClipMusicSelection: Codable, Equatable, Sendable {
    let track: AppleMusicTrack
    let start: Double
    let end: Double
    var isValid: Bool {
        !track.id.isEmpty && track.duration.isFinite && track.duration >= 1
            && start.isFinite && end.isFinite && start >= 0 && end <= track.duration && end - start >= 1
    }
    var rangeLabel: String { "\(musicTime(start))〜\(musicTime(end))" }
    var length: Double { end - start }
    // Repeat only the chosen range if the video is longer than the range.
    func songTime(at videoTime: Double) -> Double {
        guard isValid, videoTime.isFinite else { return start.isFinite ? max(0, start) : 0 }
        return start + max(0, videoTime).truncatingRemainder(dividingBy: length)
    }
    private static let decoder = JSONDecoder()
    static func decode(_ data: Data?) -> Self? {
        guard let data, let value = try? decoder.decode(Self.self, from: data), value.isValid else { return nil }
        return value
    }
}

func musicTime(_ seconds: Double) -> String {
    guard seconds.isFinite else { return "0:00" }
    let total = Int(min(max(0, seconds), 86_400))
    return String(format: "%d:%02d", total / 60, total % 60)
}
