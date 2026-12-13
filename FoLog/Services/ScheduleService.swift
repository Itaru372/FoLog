import UserNotifications
import SwiftData

@MainActor protocol ScheduleNotificationClient {
    func requestAuthorization() async throws -> Bool
    func pendingIdentifiers() async -> [String]
    func removePending(_ identifiers: [String])
    func add(_ request: UNNotificationRequest) async throws
}

@MainActor final class SystemScheduleNotificationClient: ScheduleNotificationClient {
    private let center = UNUserNotificationCenter.current()
    func requestAuthorization() async throws -> Bool {
        try await center.requestAuthorization(options: [.alert, .badge])
    }
    func pendingIdentifiers() async -> [String] {
        await center.pendingNotificationRequests().map(\.identifier)
    }
    func removePending(_ identifiers: [String]) {
        center.removePendingNotificationRequests(withIdentifiers: identifiers)
    }
    func add(_ request: UNNotificationRequest) async throws {
        try await center.add(request)
    }
}

@MainActor final class ScheduleService: NSObject, UNUserNotificationCenterDelegate {
    var onOpen: ((UUID) -> Void)? { didSet { deliver() } }
    var onOpenFocus: ((UUID) -> Void)? { didSet { deliver() } }
    private var pendingSchedule: UUID?
    private var pendingFocus: UUID?
    private let client: any ScheduleNotificationClient
    private var updateRevision: UInt64 = 0
    private var notificationUpdate: Task<Void, Error>?
    init(client: (any ScheduleNotificationClient)? = nil, registerDelegate: Bool = true) {
        self.client = client ?? SystemScheduleNotificationClient()
        super.init()
        if registerDelegate { UNUserNotificationCenter.current().delegate = self }
    }
    func open(schedule id: UUID) { pendingSchedule = id; deliver() }
    func open(focus id: UUID) { pendingFocus = id; deliver() }
    private func deliver() {
        if let onOpen, let id = pendingSchedule { pendingSchedule = nil; onOpen(id) }
        if let onOpenFocus, let id = pendingFocus { pendingFocus = nil; onOpenFocus(id) }
    }
    func update(_ schedules: [FocusSchedule]) async throws {
        let active = schedules.filter(\.enabled)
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
        let needsAuthorization = !notifications.isEmpty
        // Serialize updates so older adds never outlive a newer delete/disable, and bail out as soon as superseded.
        updateRevision &+= 1
        let revision = updateRevision
        let previous = notificationUpdate
        let client = self.client
        let update = Task { [weak self] in
            _ = await previous?.result
            defer {
                if let self, self.updateRevision == revision { self.notificationUpdate = nil }
            }
            guard let self, self.updateRevision == revision else { return }
            if needsAuthorization {
                let granted: Bool
                do {
                    granted = try await client.requestAuthorization()
                } catch {
                    guard self.updateRevision == revision else { return }
                    throw error
                }
                guard self.updateRevision == revision else { return }
                guard granted else {
                    throw NSError(domain: "FoLog", code: 2, userInfo: [NSLocalizedDescriptionKey: "通知がオフです。iPhoneの設定から通知を許可できます。"])
                }
            }
            let pending = await client.pendingIdentifiers()
            guard self.updateRevision == revision else { return }
            let stale = pending.filter { $0.hasPrefix("focus.") }
            if !stale.isEmpty { client.removePending(stale) }
            for notification in notifications {
                guard self.updateRevision == revision else { return }
                do {
                    try await client.add(notification)
                } catch {
                    guard self.updateRevision == revision else { return }
                    throw error
                }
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
