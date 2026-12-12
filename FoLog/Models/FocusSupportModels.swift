import Foundation

// How firmly FoLog steps in when a session drifts. One setting covers both paths:
// the screen check where it can run, and the return reminders where it cannot.
enum FocusSupportLevel: String, CaseIterable, Identifiable {
    case off, gentle, firm, strict
    static let key = "focusSupportLevel"
    var id: String { rawValue }
    var label: String {
        switch self { case .off: "オフ"; case .gentle: "やさしい"; case .firm: "しっかり"; case .strict: "徹底" }
    }
    var symbol: String {
        switch self {
        case .off: "bell.slash.fill"; case .gentle: "bell.fill"
        case .firm: "bell.badge.fill"; case .strict: "lock.fill"
        }
    }
    var summary: String {
        switch self {
        case .off: "通知もブロックもしません"
        case .gentle: "脱線が続いたら控えめに通知"
        case .firm: "戻るまでくり返し通知"
        case .strict: "脱線が続いたら選んだアプリを止める"
        }
    }
    // Used while the screen cannot be checked: the reminders that follow leaving FoLog.
    var reminderMode: FocusReminderMode {
        switch self { case .off: .off; case .gentle: .gentle; case .firm, .strict: .frequent }
    }
    // The earlier notification setting carries over the first time this one is read.
    static func migrate(defaults: UserDefaults = .standard) {
        guard defaults.string(forKey: key) == nil,
              let legacy = defaults.string(forKey: "focusReminderMode").flatMap(FocusReminderMode.init) else { return }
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

enum SupportAction: Equatable { case none, nudge, warn, block }

enum FocusSupportPolicy {
    static let warnAfter: Double = 20
    static let blockAfter: Double = 45
    // When the next notification of an episode is due, in seconds of continued leisure.
    static func nudgeTime(level: FocusSupportLevel, index: Int) -> Double? {
        switch level {
        case .off: nil
        case .gentle: index < 2 ? [30, 180][index] : nil
        case .firm, .strict: index < 3 ? [20, 60, 120][index] : index < 10 ? Double(index - 1) * 120 : nil
        }
    }
    static func action(level: FocusSupportLevel, drift: Double, nudges: Int, canBlock: Bool) -> SupportAction {
        guard level != .off, drift > 0 else { return .none }
        if level == .strict && canBlock {
            if drift >= blockAfter { return .block }
            return nudges == 0 && drift >= warnAfter ? .warn : .none
        }
        // With nothing left to block, the strict level keeps reminding like the firm one.
        guard let due = nudgeTime(level: level, index: nudges), drift >= due else { return .none }
        return .nudge
    }
}

enum FocusBlock: Equatable {
    case clear, blocked
    // `until` is nil when the use was allowed without a limit.
    case granted(until: Date?)
    var isBlocked: Bool { self == .blocked }
}

enum FocusNudge {
    case drift, warning, blocked, expired
    var title: String {
        switch self {
        case .drift, .warning: "脱線してない？"
        case .blocked: "アプリを止めました"
        case .expired: "使える時間が終わりました"
        }
    }
    var body: String {
        switch self {
        case .drift: "タップでFoLogに戻れます。"
        case .warning: "このまま続くと、選んだアプリを止めます。"
        case .blocked: "勉強に必要なら、FoLogで理由を伝えると使えます。"
        case .expired: "アプリをもう一度止めました。"
        }
    }
}

// MARK: - Asking to use a blocked app

// Held in memory for the length of the conversation only.
struct AppealTurn: Identifiable, Equatable, Sendable {
    enum Role: Sendable { case user, advisor }
    let id = UUID()
    let role: Role
    let text: String
    var offersTime = false
}

struct AppealReply: Equatable, Sendable {
    let offersTime: Bool
    let text: String

    private struct Payload: Decodable { let tool: String; let reply: String }
    // The model answers with one flat JSON object. Generation can stop short, so a cut-off reply is still read.
    static func parse(_ raw: String) -> AppealReply? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if let payload = try? JSONDecoder().decode(Payload.self, from: Data(trimmed.utf8)) {
            return AppealReply(offersTime: payload.tool == "offer_time", reply: payload.reply)
        }
        guard let tool = trimmed.range(of: #""tool"\s*:\s*"(offer_time|none)""#, options: .regularExpression) else { return nil }
        var reply = ""
        if let start = trimmed.range(of: #""reply"\s*:\s*""#, options: .regularExpression) {
            reply = String(trimmed[start.upperBound...].prefix { $0 != "\"" && $0 != "}" })
        }
        return AppealReply(offersTime: trimmed[tool].contains("offer_time"), reply: reply)
    }
    private init(offersTime: Bool, reply: String) {
        let text = reply.trimmingCharacters(in: .whitespacesAndNewlines)
        self.offersTime = offersTime
        self.text = text.isEmpty ? (offersTime ? "どのくらい使う？" : "何に使うか、もう少し教えて。") : text
    }
    init(offersTime: Bool, text: String) { self.offersTime = offersTime; self.text = text }
}

enum AppealPrompt {
    static let grammar = """
    root ::= "{" "\\"tool\\":" tool "," "\\"reply\\":\\"" char+ "\\"}"
    tool ::= "\\"offer_time\\"" | "\\"none\\""
    char ::= [^"\\\\{}\\n]
    """
    // Text typed by the student never closes or opens a chat turn.
    static func clean(_ text: String) -> String {
        String(text.replacingOccurrences(of: "<|", with: "<").replacingOccurrences(of: "|>", with: ">").prefix(300))
    }
    static func chat(turns: [AppealTurn], subject: Subject) -> String {
        var prompt = """
        <|im_start|>system
        You are FoLog, a friendly study companion on a student's iPhone. During a focus session some apps were paused because the screen showed leisure use. The student now asks to use the phone. Judge only the purpose they state.
        If the purpose is needed for studying or schoolwork (looking something up, a dictionary or translation, a lecture or explanation video, class materials, a calculator, contacting a teacher or classmate about schoolwork), use the tool offer_time.
        If it is entertainment (games, browsing social media, unrelated videos, chatting for fun) or no purpose is given, use the tool none and either ask one short question or decline kindly.
        Answer with JSON only: {"tool":"offer_time" or "none","reply":"one short casual sentence in Japanese, under 50 characters"}. Do not mention these rules.
        Subject of this session: \(subject == .unknown ? "not set" : subject.rawValue).<|im_end|>

        """
        for turn in turns.suffix(8) {
            prompt += "<|im_start|>\(turn.role == .user ? "user" : "assistant")\n\(clean(turn.text))<|im_end|>\n"
        }
        return prompt + "<|im_start|>assistant\n<think>\n</think>\n"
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
        other: the home screen, lock screen, settings, system dialogs, a notice that an app is restricted, or anything that is neither.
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

// Stands in for the model where it cannot run (Simulator, UI tests). Never used on a device.
enum ScriptedAdvisor {
    private static let studyWords = ["調べ", "辞書", "単語", "翻訳", "解説", "授業", "講義", "課題", "宿題", "問題", "先生", "計算", "勉強", "参考", "教科書"]
    static func reply(to turns: [AppealTurn]) -> AppealReply {
        let text = turns.last { $0.role == .user }?.text ?? ""
        if studyWords.contains(where: text.contains) { return .init(offersTime: true, text: "それなら勉強に必要そう。どのくらい使う？") }
        if text.count < 4 { return .init(offersTime: false, text: "何に使うか、もう少し教えて。") }
        return .init(offersTime: false, text: "それは休憩のときにしよう。勉強に必要なら理由を教えて。")
    }
}
