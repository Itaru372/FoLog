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
    private static let decoder = JSONDecoder()
    let activity: Activity
    let subject: Subject
    var cue: VisualCue? = nil
    static func parse(_ json: String) throws -> DeskResult {
        try decoder.decode(DeskResult.self, from: Data(json.utf8))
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
            Subject.allCases.flatMap { subject in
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
    var appleMusicData: Data?
    var dayAppleMusicData: Data?
    @Relationship(deleteRule: .cascade) var observations: [DeskObservation]
    init(targetMinutes: Int, breakMinutes: Int = 5, subject: Subject = .unknown) {
        id = UUID(); startedAt = .now; activeSeconds = 0
        self.targetMinutes = targetMinutes; self.breakMinutes = breakMinutes
        plannedSubject = subject.rawValue; state = "active"; shared = false; observations = []
        shareHistoryTracked = true
    }
    var title: String { clipSubject == .unknown ? "集中の記録" : clipSubject.label }
    var clipFiles: [String] { [videoFile, thumbnailFile, musicFile, dayMusicFile].compactMap { $0 } }
    var videoURL: URL? { ClipFiles.existing(videoFile) }
    var thumbnailURL: URL? { ClipFiles.existing(thumbnailFile) }
    var clipSubject: Subject {
        let planned = Subject(rawValue: plannedSubject) ?? .unknown
        if planned != .unknown { return planned }
        let subjects = observations.compactMap { Subject(rawValue: $0.subject) }.filter { $0 != .unknown && $0 != .other }
        return subjects.reduce(into: [Subject: Int]()) { $0[$1, default: 0] += 1 }
            .sorted { $0.value == $1.value ? $0.key.rawValue < $1.key.rawValue : $0.value > $1.value }.first?.key ?? .unknown
    }
    var suggestedCaption: String { ClipCaption.session(subject: clipSubject) }
    var displayCaption: String { clipCaption ?? suggestedCaption }
    var durationLabel: String {
        let clamped = activeSeconds.isFinite ? max(0, activeSeconds) : 0
        return clamped < 60 ? "\(Int(clamped))秒" : "\(Int(clamped) / 60)分"
    }
    var estimatedSeconds: Double {
        ObservationCoverage.total(observations.map { ($0.offset, $0.coveredUntil, Activity(rawValue: $0.activity) ?? .unknown) }, elapsed: activeSeconds)
    }
    var focusSummary: FocusSummary {
        FocusSummary(spans: observations.map { .init(start: $0.offset, end: $0.coveredUntil, state: $0.focusState) }, elapsed: activeSeconds)
    }
}
extension FocusSession {
    private struct DaySettingsSnapshot {
        let session: FocusSession
        let caption: String?
        let liked: Bool?
        let musicFile: String?
        let appleMusicData: Data?
        init(_ session: FocusSession) {
            self.session = session
            caption = session.dayCaption
            liked = session.dayClipLiked
            musicFile = session.dayMusicFile
            appleMusicData = session.dayAppleMusicData
        }
        func restore() {
            session.dayCaption = caption
            session.dayClipLiked = liked
            session.dayMusicFile = musicFile
            session.dayAppleMusicData = appleMusicData
        }
    }

    var hasDaySettings: Bool {
        dayCaption != nil || dayClipLiked != nil || dayMusicFile != nil || dayAppleMusicData != nil
    }
    static func dayOrder(_ lhs: FocusSession, _ rhs: FocusSession) -> Bool {
        lhs.startedAt == rhs.startedAt ? lhs.id.uuidString < rhs.id.uuidString : lhs.startedAt < rhs.startedAt
    }
    // Day-level edits live on the day's earliest log. If legacy data saved them on an
    // equal-startedAt sibling, keep picking that sibling so existing edits stay visible.
    static func dayAnchor(in sessions: [FocusSession]) -> FocusSession? {
        let sorted = sessions.sorted(by: dayOrder)
        guard let earliest = sorted.first else { return nil }
        return sorted.first { $0.startedAt == earliest.startedAt && $0.hasDaySettings } ?? earliest
    }

    // Mutates the active day anchor and clears any legacy day settings left on equal-startedAt
    // siblings so later edits or soundtrack removals never fall back to a stale sibling.
    // Returns audio filenames that are no longer referenced in `sessions` and can be deleted.
    @MainActor private static func updateDayAnchor(in sessions: [FocusSession], context: ModelContext,
                                                   mutate: (FocusSession) -> Void) throws -> [String] {
        guard let anchor = dayAnchor(in: sessions) else { return [] }
        let duplicates = sessions.filter { $0.id != anchor.id && $0.startedAt == anchor.startedAt }
        let backups = ([anchor] + duplicates).map(DaySettingsSnapshot.init)
        let candidateFiles = Set(backups.compactMap(\.musicFile))

        mutate(anchor)
        for sibling in duplicates {
            sibling.dayCaption = nil
            sibling.dayClipLiked = nil
            sibling.dayMusicFile = nil
            sibling.dayAppleMusicData = nil
        }
        do {
            try context.save()
        } catch {
            for backup in backups { backup.restore() }
            throw error
        }
        let stillReferenced = Set(sessions.flatMap { [$0.musicFile, $0.dayMusicFile].compactMap { $0 } })
        return candidateFiles.filter { !stillReferenced.contains($0) }.sorted()
    }

    @MainActor static func normalizeDayAnchor(in sessions: [FocusSession], context: ModelContext) throws -> [String] {
        try updateDayAnchor(in: sessions, context: context) { _ in }
    }

    @MainActor static func setDayLiked(_ value: Bool, in sessions: [FocusSession], context: ModelContext) throws -> [String] {
        try updateDayAnchor(in: sessions, context: context) { $0.dayClipLiked = value }
    }

    @MainActor static func setDaySoundtrack(file: String?, selection: ClipMusicSelection?,
                                            in sessions: [FocusSession], context: ModelContext) throws -> [String] {
        let data = try selection.map { try JSONEncoder().encode($0) }
        return try updateDayAnchor(in: sessions, context: context) {
            $0.dayMusicFile = file
            $0.dayAppleMusicData = data
        }
    }

    // Removes the log, its observations and its files. The day's memo, music and like sit on the
    // day's earliest log, so they are handed to the next one before that log goes.
    @MainActor static func delete(_ session: FocusSession, in context: ModelContext, calendar: Calendar = .current) throws {
        let id = session.id
        let start = calendar.startOfDay(for: session.startedAt)
        let end = calendar.date(byAdding: .day, value: 1, to: start) ?? start.addingTimeInterval(86_400)
        let day = try context.fetch(FetchDescriptor<FocusSession>(predicate: #Predicate {
            $0.startedAt >= start && $0.startedAt < end && $0.endedAt != nil
        })).sorted(by: dayOrder)
        var files = [session.videoFile ?? ClipFiles.video(id).lastPathComponent,
                     session.thumbnailFile ?? ClipFiles.thumbnail(id).lastPathComponent, session.musicFile]
        let anchor = dayAnchor(in: day)
        let remaining = day.filter { $0.id != id }
        let heir = anchor?.id == id ? dayAnchor(in: remaining) : nil
        if let heir {
            heir.dayCaption = heir.dayCaption ?? session.dayCaption
            heir.dayClipLiked = heir.dayClipLiked ?? session.dayClipLiked
        }
        if let heir, heir.dayMusicFile == nil, heir.dayAppleMusicData == nil {
            heir.dayMusicFile = session.dayMusicFile
            heir.dayAppleMusicData = session.dayAppleMusicData
        } else if let dayMusic = session.dayMusicFile, !remaining.contains(where: { $0.dayMusicFile == dayMusic }) {
            files.append(dayMusic)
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
        guard elapsed.isFinite, elapsed > 0 else { return 0 }
        let intervals = spans.compactMap { start, end, activity -> (Double, Double)? in
            guard [.study, .work, .reading].contains(activity), start.isFinite, end.isFinite else { return nil }
            let clippedStart = max(0, start)
            let clippedEnd = min(end, start + 60, elapsed)
            return clippedEnd > clippedStart ? (clippedStart, clippedEnd) : nil
        }.sorted { $0.0 == $1.0 ? $0.1 < $1.1 : $0.0 < $1.0 }
        var total: Double = 0
        var cursor: Double = 0
        for (start, end) in intervals {
            let effectiveStart = max(cursor, start)
            if end > effectiveStart {
                total += end - effectiveStart
                cursor = end
            }
        }
        return total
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
        case .focused: "集中"; case .still: "停滞"; case .distracted: "別のこと"
        case .away: "離席"; case .unknown: "未判定"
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
        case .screenStudy: "画面で学習の利用を確認"
        case .screenLeisure: "画面で勉強以外の利用を確認"
        case .engaged: "学習・作業の様子を確認"
        case .lowMotion: "手元の変化が30秒以上小さい"
        case .distraction: "別の活動の様子を確認"
        case .absent: "離席の様子を確認"
        case .unclear: "手元や活動がはっきりしない"
        case .unavailable: "集中判定のデータなし"
        case .manual: "自分で見直した記録"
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
        guard let motion, motion.isFinite, sampleInterval.isFinite, sampleInterval > 0, sampleInterval <= 20,
              coveredSeconds.isFinite, coveredSeconds >= 0 else {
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
    var coveragePercent: Int { Int((coverage * 100).rounded()) }
    var canScore: Bool { judged >= 30 && coverage >= 0.5 }
    init(spans: [FocusSpan], elapsed: Double) {
        let safeElapsed = elapsed.isFinite ? max(0, elapsed) : 0
        self.elapsed = safeElapsed
        var totals: [FocusState: Double] = [:]
        var cursor: Double = 0
        let sorted = spans.filter { $0.state != .unknown && $0.start.isFinite && $0.end.isFinite }
            .sorted { $0.start == $1.start ? $0.end < $1.end : $0.start < $1.start }
        for span in sorted {
            let start = max(0, cursor, span.start)
            let end = min(safeElapsed, span.end)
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
        var rSums = [UInt64](repeating: 0, count: cellCount)
        var gSums = [UInt64](repeating: 0, count: cellCount)
        var bSums = [UInt64](repeating: 0, count: cellCount)
        var counts = [Int](repeating: 0, count: cellCount)
        var totalLuma = 0.0
        var totalLumaSquare = 0.0
        rgb.withUnsafeBytes { raw in
            guard let bytes = raw.bindMemory(to: UInt8.self).baseAddress else { return }
            let grid = Self.grid
            if dimension % grid == 0 {
                let cellSize = dimension / grid
                let rowStride = dimension * 3
                let cellPixels = cellSize * cellSize
                for cellY in 0..<grid {
                    let yStart = cellY * cellSize
                    for cellX in 0..<grid {
                        let cellIndex = cellY * grid + cellX
                        let xByteStart = cellX * cellSize * 3
                        var rAcc: UInt64 = 0
                        var gAcc: UInt64 = 0
                        var bAcc: UInt64 = 0
                        var lumaAcc: UInt64 = 0
                        var lumaSqAcc: UInt64 = 0
                        for dy in 0..<cellSize {
                            var p = (yStart + dy) * rowStride + xByteStart
                            for _ in 0..<cellSize {
                                let r = UInt64(bytes[p])
                                let g = UInt64(bytes[p + 1])
                                let b = UInt64(bytes[p + 2])
                                p += 3
                                rAcc += r
                                gAcc += g
                                bAcc += b
                                let lumaInt = 299 * r + 587 * g + 114 * b
                                lumaAcc += lumaInt
                                lumaSqAcc += lumaInt * lumaInt
                            }
                        }
                        rSums[cellIndex] = rAcc
                        gSums[cellIndex] = gAcc
                        bSums[cellIndex] = bAcc
                        counts[cellIndex] = cellPixels
                        totalLuma += Double(lumaAcc)
                        totalLumaSquare += Double(lumaSqAcc)
                    }
                }
            } else {
                for y in 0..<dimension {
                    let cellY = (y * grid) / dimension
                    var rowLuma: UInt64 = 0
                    var rowLumaSq: UInt64 = 0
                    let rowBase = y * dimension * 3
                    for x in 0..<dimension {
                        let cellX = (x * grid) / dimension
                        let cellIndex = cellY * grid + cellX
                        let p = rowBase + x * 3
                        let r = UInt64(bytes[p])
                        let g = UInt64(bytes[p + 1])
                        let b = UInt64(bytes[p + 2])
                        rSums[cellIndex] += r
                        gSums[cellIndex] += g
                        bSums[cellIndex] += b
                        counts[cellIndex] += 1
                        let lumaInt = 299 * r + 587 * g + 114 * b
                        rowLuma += lumaInt
                        rowLumaSq += lumaInt * lumaInt
                    }
                    totalLuma += Double(rowLuma)
                    totalLumaSquare += Double(rowLumaSq)
                }
            }
        }
        let totalPixels = Double(dimension * dimension)
        let mean = totalLuma / (totalPixels * 255_000.0)
        let variance = max(0, totalLumaSquare / (totalPixels * 65_025_000_000.0) - mean * mean)
        usable = mean > 0.02 && mean < 0.98 && variance > 0.001
        guard usable else { channels = []; return }
        var averaged = [Double](repeating: 0, count: cellCount * 3)
        for cellIndex in 0..<cellCount {
            let scale = 255.0 * Double(max(1, counts[cellIndex]))
            let base = cellIndex * 3
            averaged[base] = Double(rSums[cellIndex]) / scale
            averaged[base + 1] = Double(gSums[cellIndex]) / scale
            averaged[base + 2] = Double(bSums[cellIndex]) / scale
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
