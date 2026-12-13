import Foundation

enum ClipCaption {
    static func emoji(_ subject: Subject) -> String {
        switch subject {
        case .math: "✏️"
        case .english, .japanese: "📖"
        case .science: "🧪"
        case .social: "🌏"
        case .programming: "💻"
        case .creative: "🎨"
        case .other, .unknown: "📚"
        }
    }
    static func session(subject: Subject) -> String {
        subject == .unknown ? "今日の記録 📚" : "\(subject.label)タイム \(emoji(subject))"
    }
    static func day(subjects: [Subject]) -> String {
        var unique: [Subject] = []
        for subject in subjects where subject != .unknown && subject != .other && !unique.contains(subject) { unique.append(subject) }
        switch unique.count {
        case 0: return "今日の記録 📚"
        case 1: return "今日は\(unique[0].label) \(emoji(unique[0]))"
        case 2: return "今日は\(unique[0].label)と\(unique[1].label) 📚"
        default: return "\(unique.prefix(2).map(\.label).joined(separator: "・"))ほか 📚"
        }
    }
}

func clipDuration(_ seconds: Double) -> String {
    guard seconds.isFinite else { return "0秒" }
    let clamped = max(0, seconds)
    let minutes = Int(clamped / 60)
    if minutes >= 60 { return minutes % 60 == 0 ? "\(minutes / 60)時間" : "\(minutes / 60)時間\(minutes % 60)分" }
    return minutes > 0 ? "\(minutes)分" : "\(Int(clamped))秒"
}
