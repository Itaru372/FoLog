import UserNotifications
import SwiftData

@MainActor final class ScheduleService: NSObject, UNUserNotificationCenterDelegate {
    var onOpen: ((UUID) -> Void)? { didSet { deliver() } }
    var onOpenFocus: ((UUID) -> Void)? { didSet { deliver() } }
    private var pendingSchedule: UUID?
    private var pendingFocus: UUID?
    private var notificationUpdate: Task<Void, Error>?
    override init() { super.init(); UNUserNotificationCenter.current().delegate = self }
    func open(schedule id: UUID) { pendingSchedule = id; deliver() }
    func open(focus id: UUID) { pendingFocus = id; deliver() }
    private func deliver() {
        if let onOpen, let id = pendingSchedule { pendingSchedule = nil; onOpen(id) }
        if let onOpenFocus, let id = pendingFocus { pendingFocus = nil; onOpenFocus(id) }
    }
    func update(_ schedules: [FocusSchedule]) async throws {
        let active = schedules.filter(\.enabled)
        let needsAuthorization = !active.isEmpty
        var notifications: [UNNotificationRequest] = []
        for schedule in active {
            guard (0...23).contains(schedule.hour), (0...59).contains(schedule.minute) else { continue }
            for weekday in schedule.weekdays where (1...7).contains(weekday) {
                let content = UNMutableNotificationContent()
                content.title = "少しだけ始めてみよう"
                content.body = "\(schedule.title) · \(schedule.durationMinutes)分。準備できたらタップしてください。"
                content.userInfo = ["scheduleID": schedule.id.uuidString]
                var components = DateComponents(); components.hour = schedule.hour; components.minute = schedule.minute; components.weekday = weekday
                notifications.append(UNNotificationRequest(identifier: "focus.\(schedule.id).\(weekday)", content: content, trigger: UNCalendarNotificationTrigger(dateMatching: components, repeats: true)))
            }
        }
        // Finish older adds before a newer update reads and clears the pending requests.
        let previous = notificationUpdate
        let update = Task {
            _ = await previous?.result
            let center = UNUserNotificationCenter.current()
            if needsAuthorization {
                let granted = try await center.requestAuthorization(options: [.alert, .badge])
                guard granted else {
                    throw NSError(domain: "FoLog", code: 2, userInfo: [NSLocalizedDescriptionKey: "通知がオフです。iPhoneの設定から通知を許可できます。"])
                }
            }
            let pending = await center.pendingNotificationRequests()
            center.removePendingNotificationRequests(withIdentifiers: pending.filter { $0.identifier.hasPrefix("focus.") }.map(\.identifier))
            for notification in notifications {
                try await center.add(notification)
            }
        }
        notificationUpdate = update
        try await update.value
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
