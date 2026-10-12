import Foundation
import SwiftData

enum Activity: String, Codable, CaseIterable {
    case study, work, reading, away, other, unknown
    var label: String { switch self {
    case .study: "勉強"; case .work: "仕事"; case .reading: "読書"
    case .away: "離席"; case .other: "その他"; case .unknown: "判定なし"
    } }
    var symbol: String { switch self {
    case .study: "pencil.and.outline"; case .work: "laptopcomputer"; case .reading: "book.closed"
    case .away: "figure.walk"; case .other: "sparkles"; case .unknown: "questionmark"
    } }
    var emoji: String { switch self {
    case .study: "✏️"; case .work: "💻"; case .reading: "📖"
    case .away: "🚶"; case .other: "🎨"; case .unknown: "🌱"
    } }
}
enum Subject: String, Codable, CaseIterable {
    case math, english, japanese, science, social, programming, creative, other, unknown
    var inferredLabel: String { self == .unknown ? "未判定" : label }
    var label: String { switch self {
    case .math: "数学"; case .english: "英語"; case .japanese: "国語"; case .science: "理科"
    case .social: "社会"; case .programming: "プログラミング"; case .creative: "制作"
    case .other: "その他"; case .unknown: "おまかせ"
    } }
}
struct DeskResult: Codable, Equatable {
    let activity: Activity
    let subject: Subject
    static func parse(_ json: String) throws -> DeskResult {
        try JSONDecoder().decode(DeskResult.self, from: Data(json.utf8))
    }
}

// A finite token grammar: generation can choose values, but cannot add prose,
// invent a category, or end before a complete JSON object.
struct TokenChoiceConstraint {
    private var choices: [[Int]]
    private var offset = 0
    let endToken: Int
    init(choices: [[Int]], endToken: Int) { self.choices = choices; self.endToken = endToken }
    var allowedTokens: Set<Int> { Set(choices.map { offset < $0.count ? $0[offset] : endToken }) }
    mutating func accept(_ token: Int) {
        choices = choices.filter { offset < $0.count ? $0[offset] == token : token == endToken }
        offset += 1
    }
}

@Model final class FocusSession {
    @Attribute(.unique) var id: UUID
    var startedAt: Date
    var endedAt: Date?
    var activeSeconds: Double
    var targetMinutes: Int
    var breakMinutes: Int
    var plannedSubject: String
    var state: String
    var selfRating: Int?
    var shared: Bool
    @Relationship(deleteRule: .cascade) var observations: [DeskObservation]
    init(targetMinutes: Int, breakMinutes: Int = 5, subject: Subject = .unknown) {
        id = UUID(); startedAt = .now; activeSeconds = 0
        self.targetMinutes = targetMinutes; self.breakMinutes = breakMinutes
        plannedSubject = subject.rawValue; state = "active"; shared = false; observations = []
    }
    var title: String {
        let subject = Subject(rawValue: plannedSubject) ?? .unknown
        if subject != .unknown { return subject.label }
        return observations.last.flatMap { Subject(rawValue: $0.subject) }.flatMap { $0 == .unknown ? nil : $0.label } ?? "集中の記録"
    }
    var durationLabel: String { activeSeconds < 60 ? "\(Int(activeSeconds))秒" : "\(Int(activeSeconds) / 60)分" }
    var estimatedSeconds: Double {
        ObservationCoverage.total(observations.map { ($0.offset, $0.coveredUntil, Activity(rawValue: $0.activity) ?? .unknown) }, elapsed: activeSeconds)
    }
}
@Model final class DeskObservation {
    var id: UUID
    var takenAt: Date
    var offset: Double
    var coveredUntil: Double
    var activity: String
    var subject: String
    var source: String
    init(offset: Double, result: DeskResult) {
        id = UUID(); takenAt = .now; self.offset = offset; coveredUntil = offset
        activity = result.activity.rawValue; subject = result.subject.rawValue; source = "model"
    }
}
@Model final class FocusSchedule {
    @Attribute(.unique) var id: UUID
    var title: String
    var hour: Int
    var minute: Int
    var weekdays: [Int]
    var durationMinutes: Int
    var subject: String
    var enabled: Bool
    init(title: String, hour: Int, minute: Int, weekdays: [Int], durationMinutes: Int, subject: Subject) {
        id = UUID(); self.title = title; self.hour = hour; self.minute = minute; self.weekdays = weekdays
        self.durationMinutes = durationMinutes; self.subject = subject.rawValue; enabled = true
    }
}
@Model final class ShareJob {
    @Attribute(.unique) var sessionID: UUID
    var payload: Data
    var createdAt: Date
    init(sessionID: UUID, payload: Data) { self.sessionID = sessionID; self.payload = payload; createdAt = .now }
}

// The sampled image describes only the following minute, never an unobserved gap.
enum ObservationCoverage {
    static func total(_ spans: [(Double, Double, Activity)], elapsed: Double) -> Double {
        spans.filter { [.study, .work, .reading].contains($0.2) }
            .reduce(0) { $0 + max(0, min($1.1, $1.0 + 60, elapsed) - $1.0) }
    }
}
struct FocusClock {
    private(set) var accumulated: Double = 0
    private var runningSince: Double?
    mutating func start(at uptime: Double) { if runningSince == nil { runningSince = uptime } }
    mutating func pause(at uptime: Double) { accumulated = elapsed(at: uptime); runningSince = nil }
    func elapsed(at uptime: Double) -> Double { accumulated + (runningSince.map { max(0, uptime - $0) } ?? 0) }
}

// Deliberately excludes images, inference text, and private self ratings.
struct SharedCard: Codable {
    let id: UUID
    let user_id: UUID
    let duration_seconds: Int
    let subject: String
    let completed_at: Date
}
