import Foundation
import SwiftData

// One schema and one container for the app and its in-process App Intents.
@MainActor enum FoLogStore {
    #if DEBUG
    static let productionContainer: Result<ModelContainer, Error> = Result {
        let testing = LaunchFlags.isUITesting
        let previewing = LaunchFlags.isDesignPreview
        if testing { UserDefaults.standard.set(false, forKey: "onboarded") }
        if testing && LaunchFlags.has("--reset-controls") {
            // Seed the persistent domain so controls can be edited during UI tests.
            // Launch-argument defaults override subsequent AppStorage writes.
            for (key, value) in ["preferredFocusMinutes": 25, "preferredBreakMinutes": 5,
                                 "dailyGoal": 60, "weeklyGoal": 300] {
                UserDefaults.standard.set(value, forKey: key)
            }
            UserDefaults.standard.set(true, forKey: "preferredCameraEnabled")
        }
        if previewing { UserDefaults.standard.set(true, forKey: "onboarded") }
        let container = try ModelContainer(for: FocusSession.self, DeskObservation.self, FocusSchedule.self, ShareJob.self, configurations: ModelConfiguration(isStoredInMemoryOnly: testing || previewing))
        if previewing {
            let includeObservations = !LaunchFlags.has("--design-no-ai")
            // Ephemeral review data. Never inserted into the user's persistent store.
            for (minutes, subject) in [(25, Subject.english), (20, Subject.math)] {
                let session = FocusSession(targetMinutes: minutes, subject: subject)
                session.startedAt = Calendar.current.startOfDay(for: .now).addingTimeInterval(Double(minutes * 60))
                session.activeSeconds = Double(minutes * 60); session.endedAt = session.startedAt.addingTimeInterval(session.activeSeconds)
                session.state = "finished"
                if includeObservations {
                    // Synthetic intervals for UI review only; no camera/AI claims.
                    // Two brief pauses and short unjudged gaps keep the exact 75% focused / 15% still / 10% unknown totals.
                    let totalIntervals = minutes * 6
                    for index in 0..<totalIntervals {
                        let observation = DeskObservation(offset: Double(index * 10), result: .init(activity: .study, subject: subject, cue: .engaged))
                        observation.coveredUntil = Double((index + 1) * 10)
                        let state: FocusState
                        if totalIntervals == 120 {
                            switch index {
                            case 39..<48, 90..<99: state = .still
                            case 24..<27, 72..<75, 111..<114, 117..<120: state = .unknown
                            default: state = .focused
                            }
                        } else {
                            switch index {
                            case 45..<56, 110..<120: state = .still
                            case 25..<28, 75..<78, 105..<108, 132..<135, 148..<150: state = .unknown
                            default: state = .focused
                            }
                        }
                        observation.focusStateRaw = state.rawValue
                        observation.focusReasonRaw = (state == .focused ? FocusReason.engaged : state == .still ? .lowMotion : .unclear).rawValue
                        session.observations.append(observation)
                    }
                }
                container.mainContext.insert(session)
            }
            if LaunchFlags.has("--design-schedules") {
                for (minute, weekdays) in [(30, [2, 4]), (0, [2, 3, 4, 5, 6])] {
                    container.mainContext.insert(FocusSchedule(title: String(localized: "After school"), hour: 19, minute: minute,
                                                               weekdays: weekdays, durationMinutes: 25, subject: .unknown))
                }
            }
            try container.mainContext.save()
        }
        return container
    }
    static var container: Result<ModelContainer, Error> { DemoMode.shared.containerResult }
    #else
    static let container: Result<ModelContainer, Error> = Result {
        return try ModelContainer(for: FocusSession.self, DeskObservation.self, FocusSchedule.self, ShareJob.self)
    }
    #endif
}
