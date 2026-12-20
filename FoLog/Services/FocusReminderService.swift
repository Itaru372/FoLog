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
    private var currentIDs: [String] = []
    private var pendingWork: Task<Void, Never>?

    init(client: (any FocusNotificationClient)? = nil) { self.client = client ?? SystemFocusNotificationClient() }

    func prepare(mode: FocusReminderMode) async {
        notice = nil; permitted = false
        guard mode != .off else { return }
        do {
            switch await client.permission() {
            case .allowed: permitted = true
            case .notDetermined: permitted = try await client.requestPermission()
            case .denied: break
            }
            if !permitted { notice = String(localized: "Return reminders are off. You can enable them in iPhone Settings.") }
        } catch { notice = String(localized: "Couldn't set up notifications. Check iPhone Settings.") }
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
            content.title = index == 0 ? String(localized: "Pick up where you left off") : String(localized: "Your session is paused")
            content.body = String(localized: "\(max(1, Int(ceil(Double(remainingSeconds) / 60)))) min left. Tap to return.")
            content.sound = .default
            content.threadIdentifier = "folog.return"
            content.userInfo = ["focusSessionID": sessionID.uuidString]
            content.interruptionLevel = .active
            let interval = max(1, now.addingTimeInterval(delay).timeIntervalSinceNow)
            return UNNotificationRequest(identifier: "\(Self.prefix)\(episode).\(index)", content: content,
                trigger: UNTimeIntervalNotificationTrigger(timeInterval: interval, repeats: false))
        }
        currentIDs = requests.map(\.identifier)
        pendingWork = Task {
            for request in requests {
                guard revision == token else { return }
                do { try await client.add(request) }
                catch {
                    guard revision == token else { return }
                    notice = String(localized: "Couldn't schedule return reminders.")
                    client.remove(currentIDs)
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
