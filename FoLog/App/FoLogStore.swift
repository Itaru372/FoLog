import Foundation
import SwiftData

// One schema and one container for the app and its in-process App Intents.
@MainActor enum FoLogStore {
    static let container: Result<ModelContainer, Error> = Result {
        #if DEBUG
        let testing = ProcessInfo.processInfo.arguments.contains("--ui-test")
        let previewing = ProcessInfo.processInfo.arguments.contains("--design-preview")
        if testing { UserDefaults.standard.set(false, forKey: "onboarded") }
        if testing && ProcessInfo.processInfo.arguments.contains("--reset-controls") {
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
            // Ephemeral review data. Never inserted into the user's persistent store.
            for (minutes, subject) in [(25, Subject.english), (20, Subject.math)] {
                let session = FocusSession(targetMinutes: minutes, subject: subject)
                session.startedAt = Calendar.current.startOfDay(for: .now).addingTimeInterval(Double(minutes * 60))
                session.activeSeconds = Double(minutes * 60); session.endedAt = session.startedAt.addingTimeInterval(session.activeSeconds)
                session.state = "finished"
                // Synthetic intervals for UI review only; no camera/AI claims.
                for index in 0..<(minutes * 6) {
                    let observation = DeskObservation(offset: Double(index * 10), result: .init(activity: .study, subject: subject, cue: .engaged))
                    observation.coveredUntil = Double((index + 1) * 10)
                    let state: FocusState = index % 20 < 15 ? .focused : index % 20 < 18 ? .still : .unknown
                    observation.focusStateRaw = state.rawValue
                    observation.focusReasonRaw = (state == .focused ? FocusReason.engaged : state == .still ? .lowMotion : .unclear).rawValue
                    session.observations.append(observation)
                }
                container.mainContext.insert(session)
            }
            if ProcessInfo.processInfo.arguments.contains("--design-schedules") {
                for minute in [30, 0] {
                    container.mainContext.insert(FocusSchedule(title: "放課後", hour: 19, minute: minute,
                                                               weekdays: [2, 4], durationMinutes: 25, subject: .unknown))
                }
            }
            try container.mainContext.save()
        }
        return container
        #else
        return try ModelContainer(for: FocusSession.self, DeskObservation.self, FocusSchedule.self, ShareJob.self)
        #endif
    }
}
