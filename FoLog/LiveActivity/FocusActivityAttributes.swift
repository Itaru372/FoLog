import ActivityKit
import Foundation

// Shared by the app and the lightweight widget extension. No camera or AI data.
struct FoLogFocusAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        enum Phase: String, Codable { case focusing, paused, away, resting, finished }
        var phase: Phase
        var remainingSeconds: Int
        var targetSeconds: Int
        var countdownEnd: Date?
        var awaySince: Date?

        var label: String {
            switch phase {
            case .focusing: "集中中"
            case .paused: "一時停止中"
            case .away: "勉強に戻る"
            case .resting: "休憩中"
            case .finished: "記録しました"
            }
        }
        var symbol: String {
            switch phase {
            case .focusing: "pencil.tip"
            case .paused: "pause.fill"
            case .away: "arrow.uturn.backward"
            case .resting: "cup.and.saucer.fill"
            case .finished: "checkmark"
            }
        }
        var timeLabel: String { String(format: "%d:%02d", max(0, remainingSeconds) / 60, max(0, remainingSeconds) % 60) }
    }
    var sessionID: UUID
    var targetMinutes: Int
}
