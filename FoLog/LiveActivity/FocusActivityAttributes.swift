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
            case .focusing: String(localized: "Focusing")
            case .paused, .away: String(localized: "Paused")
            case .resting: String(localized: "On Break")
            case .finished: String(localized: "Well Done")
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
