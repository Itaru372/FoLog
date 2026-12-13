import Foundation
import Observation
import UserNotifications

enum FocusNotificationPermission { case notDetermined, allowed, denied }

@MainActor protocol FocusNotificationClient {
    func permission() async -> FocusNotificationPermission
    func requestPermission() async throws -> Bool
    func add(_ request: UNNotificationRequest) async throws
    func remove(_ identifiers: [String])
    func identifiers() async -> [String]
}

@MainActor final class SystemFocusNotificationClient: FocusNotificationClient {
    private let center = UNUserNotificationCenter.current()
    func permission() async -> FocusNotificationPermission {
        let settings = await center.notificationSettings()
        switch settings.authorizationStatus {
        case .notDetermined: return .notDetermined
        case .authorized, .provisional, .ephemeral: return .allowed
        default: return .denied
        }
    }
    func requestPermission() async throws -> Bool {
        try await center.requestAuthorization(options: [.alert, .sound])
    }
    func add(_ request: UNNotificationRequest) async throws { try await center.add(request) }
    func remove(_ identifiers: [String]) {
        center.removePendingNotificationRequests(withIdentifiers: identifiers)
        center.removeDeliveredNotifications(withIdentifiers: identifiers)
    }
    func identifiers() async -> [String] {
        let pending = await center.pendingNotificationRequests().map(\.identifier)
        let delivered = await center.deliveredNotifications().map { $0.request.identifier }
        return pending + delivered
    }
}

@Observable @MainActor final class FocusReminderService {
    static let prefix = "folog.return."
    private(set) var notice: String?
    private(set) var permitted = false
    private let client: any FocusNotificationClient
    private var revision = UUID()
    private var prepareRevision = UUID()
    private var currentIDs: [String] = []
    private var pendingWork: Task<Void, Never>?

    init(client: (any FocusNotificationClient)? = nil) { self.client = client ?? SystemFocusNotificationClient() }

    func prepare(mode: FocusReminderMode) async {
        let token = UUID()
        prepareRevision = token
        notice = nil; permitted = false
        guard mode != .off else { return }
        do {
            let status = await client.permission()
            guard prepareRevision == token else { return }
            let granted: Bool
            switch status {
            case .allowed: granted = true
            case .notDetermined: granted = try await client.requestPermission()
            case .denied: granted = false
            }
            guard prepareRevision == token else { return }
            permitted = granted
            if !permitted { notice = "戻る通知はオフです。iPhoneの設定から許可できます。" }
        } catch {
            guard prepareRevision == token else { return }
            notice = "通知を準備できませんでした。iPhoneの設定を確認してください。"
        }
    }

    // Remove only this feature's requests. Recurring study schedules stay intact.
    func clearStale() async {
        let ids = await client.identifiers()
        // A newly scheduled episode may have started while the query was in flight.
        let keep = Set(currentIDs)
        client.remove(ids.filter { $0.hasPrefix(Self.prefix) && !keep.contains($0) })
    }

    func schedule(sessionID: UUID, remainingSeconds: Int, mode: FocusReminderMode, now: Date = .now) {
        cancel()
        guard permitted, !mode.delays.isEmpty, remainingSeconds > 0 else { return }
        let token = revision
        let episode = UUID().uuidString
        let requests = mode.delays.enumerated().map { index, delay in
            let content = UNMutableNotificationContent()
            content.title = index == 0 ? "つづきから始めよう" : "記録は止まっています"
            content.body = "あと\(max(1, Int(ceil(Double(remainingSeconds) / 60))))分。タップで戻れます。"
            content.sound = .default
            content.threadIdentifier = "folog.return"
            content.userInfo = ["focusSessionID": sessionID.uuidString]
            content.interruptionLevel = .active
            let interval = max(1, now.addingTimeInterval(delay).timeIntervalSinceNow)
            return UNNotificationRequest(identifier: "\(Self.prefix)\(episode).\(index)", content: content,
                trigger: UNTimeIntervalNotificationTrigger(timeInterval: interval, repeats: false))
        }
        let requestIDs = requests.map(\.identifier)
        currentIDs = requestIDs
        let previous = pendingWork
        pendingWork = Task {
            await previous?.value
            for request in requests {
                guard revision == token else { return }
                do { try await client.add(request) }
                catch {
                    guard revision == token else { return }
                    notice = "戻る通知を予約できませんでした。"
                    client.remove(requestIDs)
                    let dropped = Set(requestIDs)
                    currentIDs.removeAll { dropped.contains($0) }
                    return
                }
                // Returning can race an in-flight add. Remove the late addition as well.
                guard revision == token else { client.remove([request.identifier]); return }
            }
        }
    }

    // Sent at once, for a drift the screen check has seen. Removed with the rest on return.
    func nudge(_ kind: FocusNudge, sessionID: UUID) {
        guard permitted else { return }
        let content = UNMutableNotificationContent()
        content.title = kind.title
        content.body = kind.body
        content.sound = .default
        content.threadIdentifier = "folog.return"
        content.userInfo = ["focusSessionID": sessionID.uuidString]
        content.interruptionLevel = .active
        let request = UNNotificationRequest(identifier: "\(Self.prefix)nudge.\(UUID().uuidString)", content: content, trigger: nil)
        currentIDs.append(request.identifier)
        let token = revision
        let previous = pendingWork
        pendingWork = Task {
            await previous?.value
            guard revision == token else { return }
            try? await client.add(request)
            guard revision == token else { client.remove([request.identifier]); return }
        }
    }

    func cancel() {
        revision = UUID()
        client.remove(currentIDs)
        currentIDs = []
    }

    func waitForPendingWork() async { await pendingWork?.value }
}
