import Foundation

enum ClipCaption {
    static func emoji(_ subject: Subject) -> String {
        switch subject {
        case .math: "📐"
        case .study: "✏️"
        case .english, .japanese: "📖"
        case .science: "🧪"
        case .social: "🌏"
        case .programming: "💻"
        case .creative: "🎨"
        case .other, .unknown: "📚"
        }
    }
    static func session(subject: Subject) -> String {
        subject == .unknown || subject == .other ? String(localized: "Today's Log 📚") : String(localized: "\(subject.label) time \(emoji(subject))")
    }
    static func day(subjects: [Subject]) -> String {
        var unique: [Subject] = []
        for subject in subjects where subject != .unknown && subject != .other && !unique.contains(subject) { unique.append(subject) }
        switch unique.count {
        case 0: return String(localized: "Today's Log 📚")
        case 1: return String(localized: "Today: \(unique[0].label) \(emoji(unique[0]))")
        case 2: return String(localized: "Today: \(unique[0].label) & \(unique[1].label) 📚")
        default: return String(localized: "\(unique[0].label), \(unique[1].label) & more 📚")
        }
    }
}

func clipDuration(_ seconds: Double) -> String {
    DurationCopy.clip(seconds)
}
