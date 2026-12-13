import FamilyControls
import Foundation
import ManagedSettings
import Observation

// Blocks the apps chosen in settings through Screen Time. FoLog cannot see which app is in front,
// so the block covers that chosen set and nothing else.
@MainActor protocol AppShield: AnyObject {
    var ready: Bool { get }
    func block()
    func unblock()
}

@Observable @MainActor final class ScreenTimeShield: AppShield {
    private static let encoder = JSONEncoder()
    private static let decoder = JSONDecoder()
    static let shared = ScreenTimeShield()
    private static let key = "focusBlockSelection"
    private static let blockedKey = "focusBlockApplied"
    static func clearStaleBlock() {
        guard UserDefaults.standard.bool(forKey: blockedKey) else { return }
        shared.refresh()
        shared.unblock()
    }
    private(set) var authorized = AuthorizationCenter.shared.authorizationStatus == .approved
    private(set) var notice: String?
    var selection: FamilyActivitySelection {
        didSet {
            guard selection != oldValue else { return }
            defaults.set(try? Self.encoder.encode(selection), forKey: Self.key)
        }
    }
    @ObservationIgnored private let store = ManagedSettingsStore(named: .init("jp.folog.focus"))
    @ObservationIgnored private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        selection = defaults.data(forKey: Self.key).flatMap { try? Self.decoder.decode(FamilyActivitySelection.self, from: $0) } ?? .init()
    }

    var selectedCount: Int { selection.applicationTokens.count + selection.categoryTokens.count + selection.webDomainTokens.count }
    var ready: Bool { authorized && selectedCount > 0 }

    @discardableResult func requestAuthorization() async -> Bool {
        notice = nil
        do {
            try await AuthorizationCenter.shared.requestAuthorization(for: .individual)
            authorized = AuthorizationCenter.shared.authorizationStatus == .approved
        } catch { authorized = false }
        if !authorized { notice = "スクリーンタイムを使えませんでした。iPhoneの設定を確認してください。" }
        return authorized
    }
    func refresh() { authorized = AuthorizationCenter.shared.authorizationStatus == .approved }

    func block() {
        guard ready else { return }
        defaults.set(true, forKey: Self.blockedKey)
        store.shield.applications = selection.applicationTokens.isEmpty ? nil : selection.applicationTokens
        store.shield.applicationCategories = selection.categoryTokens.isEmpty ? nil : .specific(selection.categoryTokens)
        store.shield.webDomains = selection.webDomainTokens.isEmpty ? nil : selection.webDomainTokens
    }
    // Clears only FoLog's own store; limits set elsewhere on the iPhone stay as they are.
    func unblock() {
        refresh()
        guard authorized else { return }
        store.clearAllSettings()
        defaults.set(false, forKey: Self.blockedKey)
    }
}
