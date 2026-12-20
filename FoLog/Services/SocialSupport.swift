import Foundation
import CryptoKit
import Security

struct BackendConfig: Codable {
    let url: String
    let publishableKey: String
    let webAuthURL: URL?
    static var bundled: BackendConfig? {
        guard let path = Bundle.main.url(forResource: "Backend", withExtension: "json"),
              let data = try? Data(contentsOf: path), let config = try? JSONDecoder().decode(Self.self, from: data),
              config.url.hasPrefix("https://"), !config.publishableKey.isEmpty else { return nil }
        return config
    }
}

struct FriendProfile: Codable, Identifiable {
    var id: UUID
    var display_name: String
    var avatar: Int
    var focusing: Bool?
    var activity: SharedActivity? = nil
    var expires_at: Date? = nil
    var currentActivity: SharedActivity? {
        if let expires_at, expires_at <= .now { return nil }
        return activity ?? (focusing == true ? .focusing : nil)
    }
}

struct FriendCard: Codable, Identifiable {
    let id: UUID
    let user_id: UUID
    let display_name: String
    let avatar: Int
    let duration_seconds: Int
    let subject: String
    let completed_at: Date
    var reactions: Int
}

enum SocialError: LocalizedError {
    case unavailable, expired, nameRejected, reportAlreadyOpen, failed(Int)
    var errorDescription: String? { switch self {
    case .unavailable: String(localized: "Friends isn't available yet. Your own logs work on this iPhone.")
    case .expired: String(localized: "Please sign in again.")
    case .nameRejected: String(localized: "That name can't be used. Please try another.")
    case .reportAlreadyOpen: String(localized: "This group name has already been reported.")
    case .failed(let code): code == 409 ? String(localized: "This invite can't be used. Ask for a new code.") : String(localized: "Couldn't connect. Please try again in a moment.")
    } }
    static func userMessage(for error: Error) -> String {
        if let known = error as? SocialError { return known.localizedDescription }
        if let known = error as? WebAuthenticationError { return known.localizedDescription }
        return SocialError.failed(0).localizedDescription
    }
}

// Old cards used the session ID directly. Look up both IDs under the signed-in
// owner so older cards remain manageable and different accounts can share independently.
struct ShareIdentity: Hashable {
    let sessionID: UUID
    let account: UUID
    let cardID: UUID

    init(sessionID: UUID, account: UUID) {
        self.sessionID = sessionID
        self.account = account
        var bytes = Array(SHA256.hash(data: Data("FoLog shared card \(account)/\(sessionID)".utf8)).prefix(16))
        bytes[6] = (bytes[6] & 0x0f) | 0x80
        bytes[8] = (bytes[8] & 0x3f) | 0x80
        cardID = UUID(uuid: (bytes[0], bytes[1], bytes[2], bytes[3], bytes[4], bytes[5], bytes[6], bytes[7],
                            bytes[8], bytes[9], bytes[10], bytes[11], bytes[12], bytes[13], bytes[14], bytes[15]))
    }

    var cardPath: String { "/rest/v1/shared_cards?user_id=eq.\(account)&id=in.(\(sessionID),\(cardID))" }
}

enum DateFormatCache {
    private static let lock = NSLock()
    private static let fractional: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }()
    private static let standard: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime]
        return f
    }()
    static func parseISO8601(_ text: String) -> Date? {
        lock.lock()
        defer { lock.unlock() }
        return fractional.date(from: text) ?? standard.date(from: text)
    }
}

protocol AuthSessionStore {
    func read() throws -> Data?
    func write(_ data: Data) throws
    func delete() -> Bool
}

struct SecureStore: AuthSessionStore {
    private static let query: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: "jp.folog.auth", kSecAttrAccount as String: "session"]
    func read() throws -> Data? {
        var q = Self.query
        q[kSecReturnData as String] = true
        var value: CFTypeRef?
        let status = SecItemCopyMatching(q as CFDictionary, &value)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess, let data = value as? Data else { throw SocialError.expired }
        return data
    }
    func write(_ data: Data) throws {
        guard delete() else { throw SocialError.expired }
        var q = Self.query
        q[kSecValueData as String] = data
        q[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        guard SecItemAdd(q as CFDictionary, nil) == errSecSuccess else { throw SocialError.expired }
    }
    func delete() -> Bool {
        let status = SecItemDelete(Self.query as CFDictionary)
        return status == errSecSuccess || status == errSecItemNotFound
    }
}
