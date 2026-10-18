import AppIntents
import Foundation
import Observation
import SwiftData

enum FocusSubjectOption: String, AppEnum {
    case math, english, japanese, science, social, programming, creative, other, unknown

    static let typeDisplayRepresentation = TypeDisplayRepresentation(name: "教科・作業")
    static let caseDisplayRepresentations: [Self: DisplayRepresentation] = [
        .math: "数学", .english: "英語", .japanese: "国語", .science: "理科",
        .social: "社会", .programming: "プログラミング", .creative: "制作",
        .other: "その他", .unknown: "おまかせ"
    ]
    var subject: Subject { Subject(rawValue: rawValue) ?? .unknown }
}

// An in-process handoff: foreground intents never depend on a view already existing.
// Keep a cold-launch request until onboarding is complete, then consume it once.
@Observable @MainActor final class FoLogSystemRouter {
    static let shared = FoLogSystemRouter()
    enum Request: Equatable {
        case prepare(minutes: Int, subject: Subject)
        case records
    }
    var pending: Request?
}

struct PrepareFocusIntent: AppIntent {
    static let title: LocalizedStringResource = "集中を準備する"
    static let description = IntentDescription("時間と教科を選んで、FoLogの集中準備画面を開きます。カメラと開始はアプリで確認します。")
    static let openAppWhenRun = true
    @available(iOS 26.0, *) static var supportedModes: IntentModes { .foreground }

    @Parameter(title: "集中する時間（分）", default: 25, inclusiveRange: (5, 180))
    var minutes: Int
    @Parameter(title: "教科・作業", default: .unknown)
    var subject: FocusSubjectOption

    static var parameterSummary: some ParameterSummary {
        Summary("\(\.$subject)を\(\.$minutes)分、集中する準備")
    }

    @MainActor func perform() async throws -> some IntentResult {
        guard (5...180).contains(minutes) else {
            throw $minutes.needsValueError("集中する時間を5〜180分で指定してください。")
        }
        FoLogSystemRouter.shared.pending = .prepare(minutes: minutes, subject: subject.subject)
        return .result()
    }
}

struct OpenFocusRecordsIntent: AppIntent {
    static let title: LocalizedStringResource = "集中のログを開く"
    static let description = IntentDescription("FoLogに保存した集中の記録を開きます。")
    static let openAppWhenRun = true
    @available(iOS 26.0, *) static var supportedModes: IntentModes { .foreground }

    @MainActor func perform() async throws -> some IntentResult {
        FoLogSystemRouter.shared.pending = .records
        return .result()
    }
}

struct TodayFocusTotal {
    let count: Int
    let minutes: Int

    // Match the log screen's calendar-day grouping. Count saved, ended sessions only;
    // activeSeconds excludes pauses and breaks and is not an AI focus estimate.
    @MainActor static func read(in context: ModelContext, now: Date = .now, calendar: Calendar = .current) throws -> Self {
        let start = calendar.startOfDay(for: now)
        guard let end = calendar.date(byAdding: .day, value: 1, to: start) else {
            throw CocoaError(.formatting)
        }
        let descriptor = FetchDescriptor<FocusSession>(predicate: #Predicate {
            $0.startedAt >= start && $0.startedAt < end && $0.endedAt != nil
        })
        let sessions = try context.fetch(descriptor)
        let seconds = sessions.reduce(0.0) { $0 + max(0, $1.activeSeconds.isFinite ? $1.activeSeconds : 0) }
        return Self(count: sessions.count, minutes: Int(seconds / 60))
    }
}

struct GetTodayFocusIntent: AppIntent {
    static let title: LocalizedStringResource = "今日の集中時間を確認する"
    static let description = IntentDescription("今日開始して保存した記録の回数と時間を答えます。進行中の集中、休憩、一時停止は含みません。AIによる集中率とは異なります。")
    static let authenticationPolicy: IntentAuthenticationPolicy = .requiresLocalDeviceAuthentication
    @available(iOS 26.0, *) static var supportedModes: IntentModes { .background }

    @MainActor func perform() async throws -> some IntentResult & ReturnsValue<Int> & ProvidesDialog {
        let container = try FoLogStore.container.get()
        let total = try TodayFocusTotal.read(in: container.mainContext)
        if total.count == 0 {
            return .result(value: 0, dialog: "今日の保存済みの記録は、まだありません。")
        }
        if total.minutes == 0 {
            return .result(value: 0, dialog: "今日は\(total.count)回、合計1分未満の時間を記録しました。")
        }
        return .result(value: total.minutes, dialog: "今日は\(total.count)回、合計\(total.minutes)分の時間を記録しました。")
    }
}

struct FoLogShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: PrepareFocusIntent(), phrases: [
            "\(.applicationName)で集中する準備", "\(.applicationName)で集中を準備して"
        ], shortTitle: "集中を準備", systemImageName: "timer")
        AppShortcut(intent: GetTodayFocusIntent(), phrases: [
            "\(.applicationName)の今日の集中時間", "\(.applicationName)で今日はどれくらい集中した"
        ], shortTitle: "今日の集中時間", systemImageName: "clock.badge.checkmark")
        AppShortcut(intent: OpenFocusRecordsIntent(), phrases: [
            "\(.applicationName)のログを開いて", "\(.applicationName)で集中の記録を見る"
        ], shortTitle: "ログを開く", systemImageName: "square.stack")
    }
}
