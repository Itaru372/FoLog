import Foundation

// How firmly FoLog steps in when a session drifts. One setting covers both paths:
// the screen check where it can run, and the return reminders where it cannot.
enum FocusSupportLevel: String, CaseIterable, Identifiable {
    case off, gentle, firm
    static let key = "focusSupportLevel"
    var id: String { rawValue }
    var label: String {
        switch self { case .off: String(localized: "Off"); case .gentle: String(localized: "Gentle"); case .firm: String(localized: "Firm") }
    }
    var symbol: String {
        switch self {
        case .off: "bell.slash.fill"; case .gentle: "bell.fill"; case .firm: "bell.badge.fill"
        }
    }
    var summary: String {
        switch self {
        case .off: String(localized: "No screen checks or reminders")
        case .gentle: String(localized: "Gentle reminders after 30 sec")
        case .firm: String(localized: "Sooner, more frequent reminders")
        }
    }
    // Used while the screen cannot be checked: the reminders that follow leaving FoLog.
    var reminderMode: FocusReminderMode {
        switch self { case .off: .off; case .gentle: .gentle; case .firm: .frequent }
    }
    // Normalizes retired saved values and carries over the earlier notification setting once.
    static func migrate(defaults: UserDefaults = .standard) {
        if let current = defaults.string(forKey: key) {
            if FocusSupportLevel(rawValue: current) == nil {
                defaults.set(FocusSupportLevel.firm.rawValue, forKey: key)
            }
            return
        }
        guard let legacy = defaults.string(forKey: "focusReminderMode").flatMap(FocusReminderMode.init) else { return }
        let level: FocusSupportLevel = switch legacy { case .off: .off; case .gentle: .gentle; case .frequent: .firm }
        defaults.set(level.rawValue, forKey: key)
    }
}

// What a screenshot is being used for. Visible content only; never a claim about attention.
enum ScreenVerdict: String, Codable, CaseIterable, Sendable {
    case study, leisure, other, unclear
    private struct Payload: Decodable { let screen: ScreenVerdict }
    static func parse(_ json: String) throws -> ScreenVerdict {
        try JSONDecoder().decode(Payload.self, from: Data(json.utf8)).screen
    }
    var focusState: FocusState {
        switch self { case .study: .focused; case .leisure: .distracted; case .other, .unclear: .unknown }
    }
    var focusReason: FocusReason {
        switch self { case .study: .screenStudy; case .leisure: .screenLeisure; case .other, .unclear: .unclear }
    }
    var deskResult: DeskResult {
        .init(activity: self == .study ? .study : self == .leisure ? .other : .unknown, subject: .unknown)
    }
}

// Leisure only counts once it continues: one stray screen is not a drift.
struct DriftTracker {
    // Leisure screens further apart than this belong to separate episodes.
    static let gap: Double = 90
    private var since: Double?
    private var last: Double?
    private(set) var nudgesSent = 0
    mutating func reset() {
        since = nil
        last = nil
        nudgesSent = 0
    }
    mutating func markNudgeSent() { nudgesSent += 1 }
    // Seconds of continued leisure as of this sample, on the session clock.
    mutating func record(_ verdict: ScreenVerdict, at time: Double) -> Double {
        if let last, time - last > Self.gap { reset() }
        switch verdict {
        case .study: reset(); return 0
        case .other, .unclear: return 0
        case .leisure:
            let start = since ?? time
            since = start; last = time
            return time - start
        }
    }
}

enum SupportAction: Equatable { case none, nudge }

enum FocusSupportPolicy {
    // When the next notification of an episode is due, in seconds of continued leisure.
    static func nudgeTime(level: FocusSupportLevel, index: Int) -> Double? {
        switch level {
        case .off: nil
        case .gentle: index < 2 ? [30, 180][index] : nil
        case .firm: index < 3 ? [20, 60, 120][index] : index < 10 ? Double(index - 1) * 120 : nil
        }
    }
    static func action(level: FocusSupportLevel, drift: Double, nudges: Int) -> SupportAction {
        guard level != .off, drift > 0 else { return .none }
        guard let due = nudgeTime(level: level, index: nudges), drift >= due else { return .none }
        return .nudge
    }
}

enum FocusNudge {
    case drift
    var title: String {
        switch self {
        case .drift: String(localized: "Drifting off?")
        }
    }
    var body: String {
        switch self {
        case .drift: String(localized: "Tap to return to FoLog.")
        }
    }
}

enum ScreenPrompt {
    static let grammar = """
    root ::= "{" ws "\\"screen\\"" ws ":" ws screen ws "}"
    screen ::= "\\"study\\"" | "\\"leisure\\"" | "\\"other\\"" | "\\"unclear\\""
    ws ::= [ \\t\\n\\r]*
    """
    static func classify(marker: String) -> String {
        """
        <|im_start|>system
        Classify what this phone screenshot is being used for during a study session. Return JSON with one field, screen.
        study: learning or schoolwork, such as textbooks, notes, dictionaries, translation, search results or articles about a school topic, lecture or explanation videos, coding, calculators, documents, slides, or a study timer.
        leisure: entertainment or social use, such as short videos, games, social media feeds, shopping, comics, browsing entertainment videos or music, or casual chat.
        other: the home screen, lock screen, settings, system dialogs, or anything that is neither.
        unclear: a blank or unreadable image.
        A video or web page is study only when its visible content is educational. When uncertain choose other.<|im_end|>
        <|im_start|>user
        \(marker)
        Classify this screenshot. JSON only.<|im_end|>
        <|im_start|>assistant
        <think>
        </think>

        """
    }
}
