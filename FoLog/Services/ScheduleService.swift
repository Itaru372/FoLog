import UserNotifications
import SwiftData

@MainActor final class ScheduleService: NSObject, UNUserNotificationCenterDelegate {
    var onOpen: ((UUID) -> Void)?
    var onOpenFocus: ((UUID) -> Void)?
    override init() { super.init(); UNUserNotificationCenter.current().delegate = self }
    func update(_ schedules: [FocusSchedule]) async throws {
        let center = UNUserNotificationCenter.current()
        let granted = try await center.requestAuthorization(options: [.alert, .badge])
        guard granted else { throw NSError(domain: "FoLog", code: 2, userInfo: [NSLocalizedDescriptionKey: "通知がオフです。iPhoneの設定から通知を許可できます。"] ) }
        let requests = await center.pendingNotificationRequests()
        center.removePendingNotificationRequests(withIdentifiers: requests.filter { $0.identifier.hasPrefix("focus.") }.map(\.identifier))
        for schedule in schedules where schedule.enabled {
            for weekday in schedule.weekdays {
                let content = UNMutableNotificationContent()
                content.title = "少しだけ始めてみよう"
                content.body = "\(schedule.title) · \(schedule.durationMinutes)分。準備できたらタップしてください。"
                content.userInfo = ["scheduleID": schedule.id.uuidString]
                var components = DateComponents(); components.hour = schedule.hour; components.minute = schedule.minute; components.weekday = weekday
                try await center.add(UNNotificationRequest(identifier: "focus.\(schedule.id).\(weekday)", content: content, trigger: UNCalendarNotificationTrigger(dateMatching: components, repeats: true)))
            }
        }
    }
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        if let text = response.notification.request.content.userInfo["focusSessionID"] as? String, let id = UUID(uuidString: text) {
            await MainActor.run { self.onOpenFocus?(id) }
            return
        }
        guard let text = response.notification.request.content.userInfo["scheduleID"] as? String, let id = UUID(uuidString: text) else { return }
        await MainActor.run { self.onOpen?(id) }
    }
}
