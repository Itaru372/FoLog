import Foundation
import SwiftData

enum Activity: String, Codable, CaseIterable {
    case study, work, reading, away, other, unknown
    var label: String { switch self {
    case .study: String(localized: "Study"); case .work: String(localized: "Work"); case .reading: String(localized: "Reading")
    case .away: String(localized: "Away"); case .other: String(localized: "Other"); case .unknown: String(localized: "None")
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
    case study, math, english, japanese, science, social, programming, creative, other, unknown
    static let aiCases: [Subject] = [.math, .english, .japanese, .science, .social, .programming, .creative, .other, .unknown]
    static let specificCases: [Subject] = [.math, .english, .japanese, .science, .social, .programming, .creative]
    var sharedRawValue: String { Self.aiCases.contains(self) ? rawValue : Self.unknown.rawValue }
    var inferredLabel: String { self == .unknown ? String(localized: "Unjudged") : label }
    var label: String { switch self {
    case .study: String(localized: "Study")
    case .math: String(localized: "Math"); case .english: String(localized: "English"); case .japanese: String(localized: "Japanese"); case .science: String(localized: "Science")
    case .social: String(localized: "Social Studies"); case .programming: String(localized: "Coding"); case .creative: String(localized: "Creative")
    case .other: String(localized: "Other"); case .unknown: String(localized: "Auto")
    } }
    static func menuChoices(discovered: [Subject], including current: Subject) -> [Subject] {
        let specificSet = Set(discovered + [current]).intersection(specificCases)
        let specific = specificCases.filter { specificSet.contains($0) }
        return [.unknown, .study] + specific + [.other]
    }
    @MainActor static func discovered(in context: ModelContext) -> [Subject] {
        specificCases.filter { candidate in
            let raw = candidate.rawValue
            var observationFetch = FetchDescriptor<DeskObservation>(predicate: #Predicate { $0.subject == raw })
            observationFetch.fetchLimit = 1
            if (try? context.fetch(observationFetch).isEmpty) == false { return true }
            var sessionFetch = FetchDescriptor<FocusSession>(predicate: #Predicate { $0.plannedSubject == raw && $0.endedAt != nil })
            sessionFetch.fetchLimit = 1
            return (try? context.fetch(sessionFetch).isEmpty) == false
        }
    }
}
struct DeskResult: Codable, Equatable {
    let activity: Activity
    let subject: Subject
    var cue: VisualCue? = nil
    static func parse(_ json: String) throws -> DeskResult {
        try JSONDecoder().decode(DeskResult.self, from: Data(json.utf8))
    }
}

// A finite token grammar: generation can choose values, but cannot add prose,
// invent a category, or end before a complete JSON object.
struct TokenChoiceConstraint: Sendable {
    private var choices: [[Int]]
    private var offset = 0
    let endToken: Int
    init(choices: [[Int]], endToken: Int) { self.choices = choices; self.endToken = endToken }
    static func deskChoices(endToken: Int, encode: (String) -> [Int]) -> Self {
        let choices = Activity.allCases.flatMap { activity in
            Subject.aiCases.flatMap { subject in
                VisualCue.allCases.map { cue in
                    encode("{\"activity\":\"\(activity.rawValue)\",\"subject\":\"\(subject.rawValue)\",\"cue\":\"\(cue.rawValue)\"}")
                }
            }
        }
        return Self(choices: choices, endToken: endToken)
    }
    var allowedTokens: Set<Int> { Set(choices.map { offset < $0.count ? $0[offset] : endToken }) }
    var isResolved: Bool { choices.count == 1 }
    var resolvedTokens: [Int]? { choices.count == 1 ? choices[0] : nil }
    mutating func accept(_ token: Int) {
        choices = choices.filter { offset < $0.count ? $0[offset] == token : token == endToken }
        offset += 1
    }
    mutating func consumeDeterministicTokens() -> [Int] {
        var skipped: [Int] = []
        while !choices.isEmpty {
            let allowed = allowedTokens
            guard allowed.count == 1, let only = allowed.first, only != endToken else { break }
            skipped.append(only)
            accept(only)
        }
        return skipped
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
    // Kept for existing stores. Sharing is now resolved for the signed-in account.
    var shared: Bool
    // Accounts that may still have a card for this log, including interrupted uploads.
    var shareOwnerIDs: [UUID]?
    // Existing rows have no complete ownership history, even if we later learn one owner.
    var shareHistoryTracked: Bool?
    var videoFile: String?
    var thumbnailFile: String?
    var videoSeconds: Double?
    var clipState: String?
    var clipCaption: String?
    var clipLiked: Bool?
    var dayClipLiked: Bool?
    var musicFile: String?
    var dayMusicFile: String?
    var dayCaption: String?
    @Relationship(deleteRule: .cascade) var observations: [DeskObservation]
    init(targetMinutes: Int, breakMinutes: Int = 5, subject: Subject = .unknown) {
        id = UUID(); startedAt = .now; activeSeconds = 0
        self.targetMinutes = targetMinutes; self.breakMinutes = breakMinutes
        plannedSubject = subject.rawValue; state = "active"; shared = false; observations = []
        shareHistoryTracked = true
    }
    var title: String { clipSubject == .unknown ? String(localized: "Focus Log") : clipSubject.label }
    var clipFiles: [String] { [videoFile, thumbnailFile, musicFile, dayMusicFile].compactMap { $0 } }
    var videoURL: URL? { ClipFiles.existing(videoFile) }
    var thumbnailURL: URL? { ClipFiles.existing(thumbnailFile) }
    var clipSubject: Subject {
        let planned = Subject(rawValue: plannedSubject) ?? .unknown
        if planned != .unknown { return planned }
        let subjects = observations.compactMap { Subject(rawValue: $0.subject) }.filter { $0 != .unknown && $0 != .other && $0 != .study }
        return subjects.reduce(into: [Subject: Int]()) { $0[$1, default: 0] += 1 }
            .sorted { $0.value == $1.value ? $0.key.rawValue < $1.key.rawValue : $0.value > $1.value }.first?.key ?? .unknown
    }
    var suggestedCaption: String { ClipCaption.session(subject: clipSubject) }
    var displayCaption: String { clipCaption ?? suggestedCaption }
    var durationLabel: String { DurationCopy.short(activeSeconds) }
    var estimatedSeconds: Double {
        ObservationCoverage.total(observations.map { ($0.offset, $0.coveredUntil, Activity(rawValue: $0.activity) ?? .unknown) }, elapsed: activeSeconds)
    }
    var focusSpans: [FocusSpan] {
        observations.map {
            .init(start: $0.offset, end: $0.coveredUntil, state: $0.focusState,
                  manual: $0.source == "manual" || $0.focusReason == .manual)
        }
    }
    var focusSummary: FocusSummary {
        FocusSummary(spans: focusSpans, elapsed: activeSeconds)
    }
}
extension FocusSession {
    // Removes the log, its observations and its files. The day's memo, music and like sit on the
    // day's earliest log, so they are handed to the next one before that log goes.
    @MainActor static func delete(_ session: FocusSession, in context: ModelContext, calendar: Calendar = .current) throws {
        let id = session.id
        let start = calendar.startOfDay(for: session.startedAt)
        let end = calendar.date(byAdding: .day, value: 1, to: start) ?? start.addingTimeInterval(86_400)
        let day = try context.fetch(FetchDescriptor<FocusSession>(predicate: #Predicate {
            $0.startedAt >= start && $0.startedAt < end && $0.endedAt != nil
        }, sortBy: [SortDescriptor(\.startedAt)]))
        var files = [session.videoFile ?? ClipFiles.video(id).lastPathComponent,
                     session.thumbnailFile ?? ClipFiles.thumbnail(id).lastPathComponent, session.musicFile]
        let heir = day.first?.id == id ? day.dropFirst().first : nil
        if let heir {
            heir.dayCaption = heir.dayCaption ?? session.dayCaption
            heir.dayClipLiked = heir.dayClipLiked ?? session.dayClipLiked
        }
        if let heir, heir.dayMusicFile == nil {
            heir.dayMusicFile = session.dayMusicFile
        } else if !day.contains(where: { $0.id != id && $0.dayMusicFile == session.dayMusicFile }) {
            files.append(session.dayMusicFile)
        }
        context.delete(session)
        do { try context.save() } catch { context.rollback(); throw error }
        for file in files { if let url = ClipFiles.url(file) { try? FileManager.default.removeItem(at: url) } }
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
    // Optional additions migrate existing stores without fabricating old focus data.
    var focusStateRaw: String?
    var focusReasonRaw: String?
    var motionValue: Double?
    var inferenceDuration: Double?
    init(offset: Double, result: DeskResult) {
        id = UUID(); takenAt = .now; self.offset = offset; coveredUntil = offset
        activity = result.activity.rawValue; subject = result.subject.rawValue; source = "model"
    }
    // Judged from the screen of another app instead of the camera.
    convenience init(offset: Double, screen: ScreenVerdict) {
        self.init(offset: offset, result: screen.deskResult)
        source = "screen"
        focusStateRaw = screen.focusState.rawValue; focusReasonRaw = screen.focusReason.rawValue
    }
    var focusState: FocusState { FocusState(rawValue: focusStateRaw ?? "") ?? .unknown }
    var focusReason: FocusReason { FocusReason(rawValue: focusReasonRaw ?? "") ?? .unavailable }
}
enum ScheduleWeekdays {
    static let weekdays: Set<Int> = [2, 3, 4, 5, 6]
    static let weekends: Set<Int> = [1, 7]
    static let everyDay: Set<Int> = [1, 2, 3, 4, 5, 6, 7]

    static func shortSymbol(_ day: Int, calendar: Calendar = .current) -> String {
        let symbols = calendar.veryShortWeekdaySymbols
        return symbols.indices.contains(day - 1) ? symbols[day - 1] : ""
    }

    static func fullSymbol(_ day: Int, calendar: Calendar = .current) -> String {
        let symbols = calendar.weekdaySymbols
        return symbols.indices.contains(day - 1) ? symbols[day - 1] : ""
    }

    static func summary(_ days: [Int], calendar: Calendar = .current) -> String {
        let normalized = Set(days.filter { (1...7).contains($0) })
        if normalized == weekdays { return String(localized: "Weekdays") }
        if normalized == weekends { return String(localized: "Weekends") }
        if normalized == everyDay { return String(localized: "Every day") }
        return normalized.sorted().map { shortSymbol($0, calendar: calendar) }.joined(separator: " ")
    }

    static func accessibilitySummary(_ days: [Int], calendar: Calendar = .current) -> String {
        let normalized = Set(days.filter { (1...7).contains($0) })
        if normalized == weekdays { return String(localized: "Weekdays") }
        if normalized == weekends { return String(localized: "Weekends") }
        if normalized == everyDay { return String(localized: "Every day") }
        return normalized.sorted().map { fullSymbol($0, calendar: calendar) }.joined(separator: ", ")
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
    // Legacy jobs used the focus session ID here. New jobs use the account's card ID.
    @Attribute(.unique) var sessionID: UUID
    var payload: Data
    var createdAt: Date
    init(sessionID: UUID, payload: Data) { self.sessionID = sessionID; self.payload = payload; createdAt = .now }
}

enum SessionShareStatus: Equatable {
    case checking, unavailable, unshared, pending, shared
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
struct SharedCard: Codable, Identifiable {
    let id: UUID
    let user_id: UUID
    let duration_seconds: Int
    let subject: String
    let completed_at: Date
}

// Visible evidence only. These labels never claim to read a person's thoughts.
enum VisualCue: String, Codable, CaseIterable {
    case engaged, distracted, absent, unclear
}
enum FocusState: String, Codable, CaseIterable {
    case focused, still, distracted, away, unknown
    var label: String {
        switch self {
        case .focused: String(localized: "Focused"); case .still: String(localized: "Idle"); case .distracted: String(localized: "Off-task")
        case .away: String(localized: "Away"); case .unknown: String(localized: "Unjudged")
        }
    }
    var symbol: String {
        switch self {
        case .focused: "pencil.and.outline"; case .still: "pause.circle"
        case .distracted: "arrow.turn.up.right"; case .away: "figure.walk"; case .unknown: "questionmark.circle"
        }
    }
}
enum FocusReason: String, Codable {
    case engaged, lowMotion, distraction, absent, unclear, unavailable, manual, screenStudy, screenLeisure
    var label: String {
        switch self {
        case .screenStudy: String(localized: "Study app detected on screen")
        case .screenLeisure: String(localized: "Non-study app detected on screen")
        case .engaged: String(localized: "Desk activity detected")
        case .lowMotion: String(localized: "Little hand movement for 30+ sec")
        case .distraction: String(localized: "Unrelated activity detected")
        case .absent: String(localized: "Away from desk")
        case .unclear: String(localized: "Activity unclear")
        case .unavailable: String(localized: "No focus data")
        case .manual: String(localized: "Edited manually")
        }
    }
}
struct FocusDecision: Equatable {
    let state: FocusState
    let reason: FocusReason
}
struct FocusEvidence {
    private(set) var stillSeconds: Double = 0
    mutating func reset() { stillSeconds = 0 }
    mutating func evaluate(result: DeskResult, motion: Double?, sampleInterval: Double,
                           coveredSeconds: Double, usable: Bool) -> FocusDecision {
        guard usable else { reset(); return .init(state: .unknown, reason: .unclear) }
        if result.activity == .away || result.cue == .absent {
            reset(); return .init(state: .away, reason: .absent)
        }
        if result.cue == .distracted {
            reset(); return .init(state: .distracted, reason: .distraction)
        }
        guard [.study, .work, .reading].contains(result.activity), result.cue == .engaged else {
            reset(); return .init(state: .unknown, reason: .unclear)
        }
        guard let motion, sampleInterval > 0, sampleInterval <= 20 else {
            reset(); return .init(state: .unknown, reason: .unclear)
        }
        // Ignore global exposure changes in MotionSignature; a camera bump resets continuity.
        if motion > 0.18 { reset(); return .init(state: .unknown, reason: .unclear) }
        stillSeconds = motion < 0.012 ? stillSeconds + coveredSeconds : 0
        return stillSeconds >= 30 ? .init(state: .still, reason: .lowMotion) : .init(state: .focused, reason: .engaged)
    }
}
struct FocusSpan {
    let start: Double
    let end: Double
    let state: FocusState
    var manual = false
}
struct FocusTimelineSegment: Equatable {
    var start: Double
    var end: Double
    let state: FocusState
}
enum FocusTimelineLayout {
    // Merges adjacent spans of the same state and bridges brief inference gaps
    // so the timeline reads as a continuous flow while keeping long or manual unjudged gaps visible.
    static func segments(spans: [FocusSpan], elapsed: Double) -> [FocusTimelineSegment] {
        guard elapsed > 0 else { return [] }
        let bridgeGap = min(30.0, elapsed * 0.05)
        let manualUnknowns = spans
            .filter { $0.state == .unknown && $0.manual }
            .compactMap { span -> (start: Double, end: Double)? in
                let start = max(0, min(elapsed, span.start))
                let end = max(start, min(elapsed, span.end))
                return end > start ? (start, end) : nil
            }
        func crossesManualUnknown(_ start: Double, _ end: Double) -> Bool {
            end > start && manualUnknowns.contains { $0.start < end && $0.end > start }
        }
        let judged = spans
            .filter { $0.state != .unknown }
            .compactMap { span -> FocusTimelineSegment? in
                let start = max(0, min(elapsed, span.start))
                let end = max(start, min(elapsed, span.end))
                return end > start ? FocusTimelineSegment(start: start, end: end, state: span.state) : nil
            }
            .sorted { $0.start == $1.start ? $0.end < $1.end : $0.start < $1.start }
        guard !judged.isEmpty else { return [] }

        var result: [FocusTimelineSegment] = []
        for span in judged {
            if let lastIndex = result.indices.last {
                let gap = span.start - result[lastIndex].end
                let blocked = crossesManualUnknown(result[lastIndex].end, span.start)
                if result[lastIndex].state == span.state, gap <= bridgeGap, !blocked {
                    result[lastIndex].end = max(result[lastIndex].end, span.end)
                    continue
                }
                if gap > 0, gap <= bridgeGap, !blocked {
                    result[lastIndex].end = span.start
                }
            }
            result.append(span)
        }
        if result[0].start <= bridgeGap, !crossesManualUnknown(0, result[0].start) {
            result[0].start = 0
        }
        let lastIndex = result.count - 1
        if elapsed - result[lastIndex].end <= bridgeGap, !crossesManualUnknown(result[lastIndex].end, elapsed) {
            result[lastIndex].end = elapsed
        }
        return result
    }
}
enum FocusScoreAvailability: Equatable, Sendable {
    case available(Int)
    case needsModel
    case needsRating
    case insufficientData

    var displayEstimate: Int? {
        guard case let .available(value) = self else { return nil }
        return Self.roundForDisplay(value)
    }

    static func roundForDisplay(_ value: Int) -> Int {
        ((value + 2) / 5) * 5
    }
}
struct FocusSummary {
    let elapsed: Double
    let focused: Double
    let still: Double
    let distracted: Double
    let away: Double
    let unknown: Double
    var judged: Double { focused + still + distracted + away }
    var coverage: Double { elapsed > 0 ? judged / elapsed : 0 }
    // Whole-session percentage: pauses and breaks are already excluded by FocusClock.
    var focusPercent: Int? { judged > 0 && elapsed > 0 ? Int((focused / elapsed * 100).rounded()) : nil }
    var assessedPercent: Int? { judged > 0 ? Int((focused / judged * 100).rounded()) : nil }
    // All user-facing focus estimates share one denominator and exclude self-ratings.
    var displayedFocusPercent: Int? {
        guard canScore, let assessedPercent else { return nil }
        return FocusScoreAvailability.roundForDisplay(assessedPercent)
    }
    var coveragePercent: Int { Int((coverage * 100).rounded()) }
    var canScore: Bool { judged >= 30 && coverage >= 0.5 }
    init(spans: [FocusSpan], elapsed: Double) {
        self.elapsed = max(0, elapsed)
        var totals: [FocusState: Double] = [:]
        var cursor: Double = 0
        for span in spans.sorted(by: { $0.start < $1.start }) {
            let start = max(0, cursor, span.start)
            let end = min(max(0, elapsed), span.end)
            guard end > start else { continue }
            totals[span.state, default: 0] += end - start
            cursor = end
        }
        focused = totals[.focused, default: 0]; still = totals[.still, default: 0]
        distracted = totals[.distracted, default: 0]; away = totals[.away, default: 0]
        unknown = max(0, self.elapsed - focused - still - distracted - away)
    }
    func score(rating: Int?) -> Int? {
        guard canScore, let rating, (1...5).contains(rating) else { return nil }
        // AI part uses judged time so missing/thermal/slow-inference gaps are not failures.
        let ai = focused / judged * 100
        let personal = Double(rating - 1) / 4 * 100
        return Int((ai * 0.7 + personal * 0.3).rounded())
    }
    func scoreAvailability(rating: Int?, modelInstalled: Bool) -> FocusScoreAvailability {
        if canScore {
            if let value = score(rating: rating) { return .available(value) }
            return .needsRating
        }
        return judged == 0 && !modelInstalled ? .needsModel : .insufficientData
    }
}

// Skips redundant VLM inference when successive frames are practically static,
// while forcing a periodic refresh so gradual changes are never missed.
struct DeskFrameGate {
    static let motionThreshold: Double = 0.006
    static let maxConsecutiveSkips = 2
    private var lastClearResult: DeskResult?
    private var consecutiveSkips = 0

    mutating func reset() {
        lastClearResult = nil
        consecutiveSkips = 0
    }

    mutating func cachedResult(usable: Bool, motion: Double?) -> DeskResult? {
        guard usable, let lastClearResult, let motion, motion < Self.motionThreshold,
              consecutiveSkips < Self.maxConsecutiveSkips else { return nil }
        consecutiveSkips += 1
        return lastClearResult
    }

    mutating func record(_ result: DeskResult) {
        consecutiveSkips = 0
        if result.activity != .unknown && result.cue != .unclear {
            lastClearResult = result
        } else {
            lastClearResult = nil
        }
    }
}

// Full-frame RGB grid signature for another app's screen so changes at edges or corners are never ignored.
struct ScreenSignature {
    private static let grid = 32
    private static let meanThreshold: Double = 0.004
    private static let maxCellThreshold: Double = 0.02
    private var channels: [Double]
    let usable: Bool

    init(rgb: Data, dimension: Int = CameraService.dimension) {
        let cellCount = Self.grid * Self.grid
        guard dimension >= Self.grid, rgb.count == dimension * dimension * 3 else {
            channels = []; usable = false; return
        }
        var sums = [Double](repeating: 0, count: cellCount * 3)
        var counts = [Int](repeating: 0, count: cellCount)
        var lumaSum = 0.0
        var lumaSquareSum = 0.0
        rgb.withUnsafeBytes { raw in
            let bytes = raw.bindMemory(to: UInt8.self)
            for y in 0..<dimension {
                let cellY = (y * Self.grid) / dimension
                for x in 0..<dimension {
                    let cellX = (x * Self.grid) / dimension
                    let cellIndex = cellY * Self.grid + cellX
                    let pixelIndex = (y * dimension + x) * 3
                    let r = Double(bytes[pixelIndex]) / 255
                    let g = Double(bytes[pixelIndex + 1]) / 255
                    let b = Double(bytes[pixelIndex + 2]) / 255
                    let luma = r * 0.299 + g * 0.587 + b * 0.114
                    lumaSum += luma
                    lumaSquareSum += luma * luma
                    let base = cellIndex * 3
                    sums[base] += r
                    sums[base + 1] += g
                    sums[base + 2] += b
                    counts[cellIndex] += 1
                }
            }
        }
        let totalPixels = Double(dimension * dimension)
        let mean = lumaSum / totalPixels
        let variance = max(0, lumaSquareSum / totalPixels - mean * mean)
        usable = mean > 0.02 && mean < 0.98 && variance > 0.001
        guard usable else { channels = []; return }
        var averaged = [Double](repeating: 0, count: cellCount * 3)
        for cellIndex in 0..<cellCount {
            let count = Double(max(1, counts[cellIndex]))
            let base = cellIndex * 3
            averaged[base] = sums[base] / count
            averaged[base + 1] = sums[base + 1] / count
            averaged[base + 2] = sums[base + 2] / count
        }
        channels = averaged
    }

    func matches(_ previous: ScreenSignature) -> Bool {
        guard usable, previous.usable, channels.count == previous.channels.count, !channels.isEmpty else { return false }
        var totalDiff = 0.0
        var maxCellDiff = 0.0
        let cellCount = Self.grid * Self.grid
        for cellIndex in 0..<cellCount {
            let base = cellIndex * 3
            let cellDiff = (abs(channels[base] - previous.channels[base])
                + abs(channels[base + 1] - previous.channels[base + 1])
                + abs(channels[base + 2] - previous.channels[base + 2])) / 3
            totalDiff += cellDiff
            if cellDiff > maxCellDiff { maxCellDiff = cellDiff }
        }
        return (totalDiff / Double(cellCount)) < Self.meanThreshold && maxCellDiff < Self.maxCellThreshold
    }

    mutating func clear() {
        for index in channels.indices { channels[index] = 0 }
        channels.removeAll()
    }
}

struct ScreenFrameGate {
    static let maxConsecutiveSkips = 3
    private var lastSignature: ScreenSignature?
    private var lastVerdict: ScreenVerdict?
    private var consecutiveSkips = 0

    mutating func reset() {
        lastSignature?.clear()
        lastSignature = nil
        lastVerdict = nil
        consecutiveSkips = 0
    }

    mutating func cachedVerdict(signature: ScreenSignature) -> ScreenVerdict? {
        guard signature.usable, let previous = lastSignature, let verdict = lastVerdict,
              signature.matches(previous),
              consecutiveSkips < Self.maxConsecutiveSkips else { return nil }
        consecutiveSkips += 1
        return verdict
    }

    mutating func record(_ verdict: ScreenVerdict, signature: ScreenSignature) {
        consecutiveSkips = 0
        lastSignature?.clear()
        // Cache only `.study`; `.leisure` is always freshly judged so transitions back to study and drift timing are never delayed.
        if signature.usable && verdict == .study {
            lastSignature = signature
            lastVerdict = verdict
        } else {
            lastSignature = nil
            lastVerdict = nil
        }
    }
}
