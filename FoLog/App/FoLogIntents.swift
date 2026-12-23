import AppIntents
import Foundation
import Observation
import SwiftData

enum FocusSubjectOption: String, AppEnum {
    case study, math, english, japanese, science, social, programming, creative, other, unknown

    static let typeDisplayRepresentation = TypeDisplayRepresentation(name: "Subject or Activity")
    static let caseDisplayRepresentations: [Self: DisplayRepresentation] = [
        .study: "Study", .math: "Math", .english: "English", .japanese: "Japanese", .science: "Science",
        .social: "Social Studies", .programming: "Coding", .creative: "Creative",
        .other: "Other", .unknown: "Auto"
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
    static let title: LocalizedStringResource = "Prepare Focus"
    static let description = IntentDescription("Choose a duration and subject to open the FoLog setup screen. Camera and start are confirmed in the app.")
    static let openAppWhenRun = true
    @available(iOS 26.0, *) static var supportedModes: IntentModes { .foreground }

    @Parameter(title: "Focus duration (min)", default: 25, inclusiveRange: (5, 180))
    var minutes: Int
    @Parameter(title: "Subject or Activity", default: .unknown)
    var subject: FocusSubjectOption

    static var parameterSummary: some ParameterSummary {
        Summary("Prepare \(\.$minutes) min of \(\.$subject)")
    }

    @MainActor func perform() async throws -> some IntentResult {
        guard (5...180).contains(minutes) else {
            throw $minutes.needsValueError("Choose a focus duration between 5 and 180 minutes.")
        }
        FoLogSystemRouter.shared.pending = .prepare(minutes: minutes, subject: subject.subject)
        return .result()
    }
}

struct OpenFocusRecordsIntent: AppIntent {
    static let title: LocalizedStringResource = "Open Focus Logs"
    static let description = IntentDescription("Opens your saved focus logs in FoLog.")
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
    static let title: LocalizedStringResource = "Check Today's Focus Time"
    static let description = IntentDescription("Reports the count and total time of logs started and saved today. Excludes active sessions, breaks, and pauses. This differs from AI focus rate.")
    static let authenticationPolicy: IntentAuthenticationPolicy = .requiresLocalDeviceAuthentication
    @available(iOS 26.0, *) static var supportedModes: IntentModes { .background }

    @MainActor func perform() async throws -> some IntentResult & ReturnsValue<Int> & ProvidesDialog {
        let container = try FoLogStore.container.get()
        let total = try TodayFocusTotal.read(in: container.mainContext)
        if total.count == 0 {
            return .result(value: 0, dialog: "No logs saved today yet.")
        }
        if total.minutes == 0 {
            return .result(value: 0, dialog: "You logged \(total.count) sessions under 1 minute today.")
        }
        let duration = DurationCopy.minutes(total.minutes)
        if total.count == 1 {
            return .result(value: total.minutes, dialog: "You logged 1 session for \(duration) today.")
        }
        return .result(value: total.minutes, dialog: "You logged \(total.count) sessions for \(duration) today.")
    }
}

struct FoLogShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: PrepareFocusIntent(), phrases: [
            "Prepare to focus in \(.applicationName)", "Get ready to focus with \(.applicationName)"
        ], shortTitle: "Prepare Focus", systemImageName: "timer")
        AppShortcut(intent: GetTodayFocusIntent(), phrases: [
            "Today's focus time in \(.applicationName)", "How long have I focused today in \(.applicationName)"
        ], shortTitle: "Today's Focus", systemImageName: "clock.badge.checkmark")
        AppShortcut(intent: OpenFocusRecordsIntent(), phrases: [
            "Open logs in \(.applicationName)", "Show my focus logs in \(.applicationName)"
        ], shortTitle: "Open Logs", systemImageName: "square.stack")
    }
}
