import UserNotifications
import SwiftData

enum ScheduleError: LocalizedError {
    case notificationsDisabled
    case updateFailed

    var errorDescription: String? {
        switch self {
        case .notificationsDisabled: String(localized: "Notifications are off. You can allow them in iPhone Settings.")
        case .updateFailed: String(localized: "Couldn't update schedule notifications.")
        }
    }

    static func userMessage(for error: Error) -> String {
        (error as? ScheduleError)?.localizedDescription ?? ScheduleError.updateFailed.localizedDescription
    }
}

@MainActor final class ScheduleService: NSObject, UNUserNotificationCenterDelegate {
    var onOpen: ((UUID) -> Void)? { didSet { deliver() } }
    var onOpenFocus: ((UUID) -> Void)? { didSet { deliver() } }
    private var pendingSchedule: UUID?
    private var pendingFocus: UUID?
    override init() { super.init(); UNUserNotificationCenter.current().delegate = self }
    func open(schedule id: UUID) { pendingSchedule = id; deliver() }
    func open(focus id: UUID) { pendingFocus = id; deliver() }
    private func deliver() {
        if let onOpen, let id = pendingSchedule { pendingSchedule = nil; onOpen(id) }
        if let onOpenFocus, let id = pendingFocus { pendingFocus = nil; onOpenFocus(id) }
    }
    func update(_ schedules: [FocusSchedule]) async throws {
        let center = UNUserNotificationCenter.current()
        let granted = try await center.requestAuthorization(options: [.alert, .badge])
        guard granted else { throw ScheduleError.notificationsDisabled }
        let requests = await center.pendingNotificationRequests()
        center.removePendingNotificationRequests(withIdentifiers: requests.filter { $0.identifier.hasPrefix("focus.") }.map(\.identifier))
        for schedule in schedules where schedule.enabled {
            for weekday in schedule.weekdays {
                let content = UNMutableNotificationContent()
                content.title = String(localized: "Start with a quick session")
                content.body = String(localized: "\(schedule.title) · \(schedule.durationMinutes) min. Tap when you're ready.")
                content.userInfo = ["scheduleID": schedule.id.uuidString]
                var components = DateComponents(); components.hour = schedule.hour; components.minute = schedule.minute; components.weekday = weekday
                try await center.add(UNNotificationRequest(identifier: "focus.\(schedule.id).\(weekday)", content: content, trigger: UNCalendarNotificationTrigger(dateMatching: components, repeats: true)))
            }
        }
    }
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        if let text = response.notification.request.content.userInfo["focusSessionID"] as? String, let id = UUID(uuidString: text) {
            await MainActor.run { self.open(focus: id) }
            return
        }
        guard let text = response.notification.request.content.userInfo["scheduleID"] as? String, let id = UUID(uuidString: text) else { return }
        await MainActor.run { self.open(schedule: id) }
    }
}
