import SwiftUI
import AuthenticationServices
import CryptoKit
import Security
import SwiftData

struct BackendConfig: Codable {
    let url: String
    let publishableKey: String
    static var bundled: BackendConfig? {
        guard let path = Bundle.main.url(forResource: "Backend", withExtension: "json"),
              let data = try? Data(contentsOf: path), let config = try? JSONDecoder().decode(Self.self, from: data),
              config.url.hasPrefix("https://"), !config.publishableKey.isEmpty else { return nil }
        return config
    }
}
private struct AuthSession: Codable {
    struct User: Codable { let id: UUID }
    let access_token: String
    let refresh_token: String
    let expires_at: Double?
    let expires_in: Double?
    let user: User
}
struct FriendProfile: Codable, Identifiable {
    var id: UUID
    var display_name: String
    var avatar: Int
    var focusing: Bool?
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
    case unavailable, expired, failed(Int)
    var errorDescription: String? { switch self {
    case .unavailable: "友だち機能は接続準備中です。自分の記録はこのiPhoneで使えます。"
    case .expired: "もう一度サインインしてください。"
    case .failed(let code): code == 409 ? "この招待は使えません。新しいコードをもらってね。" : "接続できませんでした。少し待って再試行してね。"
    } }
}

@Observable @MainActor final class SocialService {
    var friends: [FriendProfile] = []
    var cards: [FriendCard] = []
    var errorMessage: String?
    var userID: UUID?
    var busy = false
    var inviteCode: String?
    var sharePresence = false
    private var session: AuthSession?
    private var expiration = Date.distantPast
    private var nonce = ""
    private var flushing: Task<Void, Never>?
    private var refreshingToken: Task<Data, Error>?
    private var withdrawing = Set<UUID>()
    private let config = BackendConfig.bundled
    var available: Bool {
        #if LOCAL_ONLY
        return false
        #else
        return config != nil
        #endif
    }
    private let encoder: JSONEncoder = { let e = JSONEncoder(); e.dateEncodingStrategy = .iso8601; return e }()
    private let decoder: JSONDecoder = {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .custom { decoder in
            let text = try decoder.singleValueContainer().decode(String.self)
            let formatter = ISO8601DateFormatter(); formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            if let date = formatter.date(from: text) { return date }
            formatter.formatOptions = [.withInternetDateTime]
            guard let date = formatter.date(from: text) else { throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "Invalid date")) }
            return date
        }; return d
    }()
    init() {
        guard available else { return }
        if let data = SecureStore.read(), let session = try? decoder.decode(AuthSession.self, from: data) { self.session = session; userID = session.user.id; expiration = Date(timeIntervalSince1970: session.expires_at ?? 0) }
    }
    func prepareApple(_ request: ASAuthorizationAppleIDRequest) {
        var bytes = [UInt8](repeating: 0, count: 32)
        guard SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes) == errSecSuccess else { errorMessage = "サインインを準備できませんでした。"; return }
        nonce = bytes.map { String(format: "%02x", $0) }.joined()
        request.nonce = SHA256.hash(data: Data(nonce.utf8)).map { String(format: "%02x", $0) }.joined()
        request.requestedScopes = []
    }
    func finishApple(_ result: Result<ASAuthorization, Error>) async {
        busy = true; defer { busy = false }
        do {
            let authorization = try result.get()
            guard let credential = authorization.credential as? ASAuthorizationAppleIDCredential,
                  let token = credential.identityToken, let text = String(data: token, encoding: .utf8) else { throw SocialError.expired }
            let data = try await request("/auth/v1/token?grant_type=id_token", method: "POST", object: ["provider": "apple", "id_token": text, "nonce": nonce], authorized: false)
            try acceptAuth(data)
            _ = try await request("/rest/v1/rpc/ensure_profile", method: "POST", object: [:])
            await refresh()
        } catch { errorMessage = error.localizedDescription }
    }
    private func acceptAuth(_ data: Data) throws {
        let session = try decoder.decode(AuthSession.self, from: data)
        self.session = session; userID = session.user.id
        expiration = Date(timeIntervalSince1970: session.expires_at ?? Date.now.timeIntervalSince1970 + (session.expires_in ?? 3600))
        try SecureStore.write(try encoder.encode(session))
    }
    private func accessToken() async throws -> String {
        guard let session else { throw SocialError.expired }
        if expiration.timeIntervalSinceNow < 120 {
            if let refreshingToken {
                _ = try await refreshingToken.value
                guard let current = self.session else { throw SocialError.expired }
                return current.access_token
            }
            let task = Task {
                let data = try await request("/auth/v1/token?grant_type=refresh_token", method: "POST", object: ["refresh_token": session.refresh_token], authorized: false)
                guard self.session?.refresh_token == session.refresh_token else { throw SocialError.expired }
                try acceptAuth(data)
                return data
            }
            refreshingToken = task
            defer { refreshingToken = nil }
            _ = try await task.value
        }
        guard let current = self.session else { throw SocialError.expired }
        return current.access_token
    }
    private func request(_ path: String, method: String = "GET", object: [String: Any]? = nil, data: Data? = nil, authorized: Bool = true) async throws -> Data {
        guard available, let config, let url = URL(string: config.url + path) else { throw SocialError.unavailable }
        var request = URLRequest(url: url); request.httpMethod = method; request.timeoutInterval = 20
        request.setValue(config.publishableKey, forHTTPHeaderField: "apikey")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("resolution=merge-duplicates", forHTTPHeaderField: "Prefer")
        if authorized { request.setValue("Bearer \(try await accessToken())", forHTTPHeaderField: "Authorization") }
        if let data { request.httpBody = data } else if let object { request.httpBody = try JSONSerialization.data(withJSONObject: object) }
        let (body, response) = try await URLSession.shared.data(for: request)
        guard let response = response as? HTTPURLResponse, (200..<300).contains(response.statusCode) else { throw SocialError.failed((response as? HTTPURLResponse)?.statusCode ?? 0) }
        return body
    }
    func refresh() async {
        guard userID != nil else { return }
        do {
            let friendData = try await request("/rest/v1/rpc/friend_list", method: "POST", object: [:])
            friends = try decoder.decode([FriendProfile].self, from: friendData)
            let cardData = try await request("/rest/v1/rpc/friend_cards", method: "POST", object: [:])
            cards = try decoder.decode([FriendCard].self, from: cardData)
        } catch { errorMessage = error.localizedDescription }
    }
    func createInvite() async {
        do {
            let data = try await request("/rest/v1/rpc/create_invite", method: "POST", object: [:])
            inviteCode = try decoder.decode(String.self, from: data)
        } catch { errorMessage = error.localizedDescription }
    }
    func redeem(_ code: String) async {
        do { let data = try await request("/rest/v1/rpc/redeem_invite", method: "POST", object: ["invite_code": code.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()]); guard try decoder.decode(Bool.self, from: data) else { throw SocialError.failed(409) }; errorMessage = nil; await refresh() }
        catch { errorMessage = error.localizedDescription }
    }
    func updateProfile(name: String, avatar: Int) async {
        guard let userID else { return }
        do { _ = try await request("/rest/v1/profiles?id=eq.\(userID)", method: "PATCH", object: ["display_name": String(name.prefix(30)), "avatar": max(0, min(3, avatar))]); await refresh() }
        catch { errorMessage = error.localizedDescription }
    }
    func presence(focusing: Bool) async {
        guard userID != nil else { return }
        do { _ = try await request("/rest/v1/rpc/set_presence", method: "POST", object: ["is_focusing": focusing && sharePresence]) }
        catch { /* Expiring server presence handles network loss. */ }
    }
    func enqueue(_ session: FocusSession, context: ModelContext) {
        guard available, let userID, session.endedAt != nil else { return }
        do {
            let card = SharedCard(id: session.id, user_id: userID, duration_seconds: Int(session.activeSeconds), subject: session.plannedSubject, completed_at: session.endedAt!)
            let jobs = try context.fetch(FetchDescriptor<ShareJob>())
            if let job = jobs.first(where: { $0.sessionID == session.id }) { job.payload = try encoder.encode(card) }
            else { context.insert(ShareJob(sessionID: session.id, payload: try encoder.encode(card))) }
            session.shared = true; try context.save()
            Task { await flush(context) }
        } catch { errorMessage = "共有の準備ができませんでした。" }
    }
    func flush(_ context: ModelContext) async {
        guard available, userID != nil else { return }
        if let flushing { await flushing.value; return }
        let task = Task { await performFlush(context) }
        flushing = task; await task.value; flushing = nil
    }
    private func performFlush(_ context: ModelContext) async {
        guard let userID else { return }
        let jobs = (try? context.fetch(FetchDescriptor<ShareJob>())) ?? []
        for job in jobs {
            guard !withdrawing.contains(job.sessionID) else { continue }
            guard let card = try? decoder.decode(SharedCard.self, from: job.payload), card.user_id == userID else { continue }
            do { _ = try await request("/rest/v1/shared_cards", method: "POST", data: job.payload); context.delete(job); try context.save() }
            catch { errorMessage = "共有は接続が戻ったら再送します。"; break }
        }
        await refresh()
    }
    func unshare(_ session: FocusSession, context: ModelContext) async {
        withdrawing.insert(session.id)
        defer { withdrawing.remove(session.id) }
        await flushing?.value
        do {
            // Delete remote first; do not show a false success while offline.
            _ = try await request("/rest/v1/shared_cards?id=eq.\(session.id)", method: "DELETE")
            let jobs = try context.fetch(FetchDescriptor<ShareJob>()).filter { $0.sessionID == session.id }
            jobs.forEach { context.delete($0) }; session.shared = false; try context.save(); await refresh()
        } catch { errorMessage = "共有を取り消せませんでした。接続後にもう一度試してね。" }
    }
    func react(_ card: FriendCard, emoji: String) async {
        guard let userID else { return }
        do { _ = try await request("/rest/v1/reactions", method: "POST", object: ["card_id": card.id.uuidString, "user_id": userID.uuidString, "emoji": emoji]); await refresh() }
        catch { errorMessage = error.localizedDescription }
    }
    func block(_ friend: FriendProfile) async {
        do { _ = try await request("/rest/v1/rpc/block_friend", method: "POST", object: ["target_id": friend.id.uuidString]); await refresh() }
        catch { errorMessage = error.localizedDescription }
    }
    func report(_ friend: FriendProfile) async {
        guard let userID else { return }
        do { _ = try await request("/rest/v1/reports", method: "POST", object: ["reporter_id": userID.uuidString, "target_id": friend.id.uuidString, "reason": "プロフィール・交流についての報告"]); errorMessage = "報告を送信しました。" }
        catch { errorMessage = error.localizedDescription }
    }
    func signOut(context: ModelContext) async {
        await presence(focusing: false)
        _ = try? await request("/auth/v1/logout?scope=local", method: "POST", object: [:])
        SecureStore.delete(); session = nil; userID = nil; friends = []; cards = []; sharePresence = false
        (try? context.fetch(FetchDescriptor<ShareJob>()))?.forEach { context.delete($0) }; try? context.save()
    }
    func deleteAccount(authorization: Result<ASAuthorization, Error>, context: ModelContext) async {
        do {
            let credential = try authorization.get().credential as? ASAuthorizationAppleIDCredential
            guard let code = credential?.authorizationCode, let text = String(data: code, encoding: .utf8) else { throw SocialError.expired }
            _ = try await request("/functions/v1/delete-account", method: "POST", object: ["appleAuthorizationCode": text])
            await signOut(context: context)
        } catch { errorMessage = "アカウントを削除できませんでした。接続を確認して再試行してください。" }
    }
}
private enum SecureStore {
    static let query: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: "jp.folog.auth", kSecAttrAccount as String: "session"]
    static func read() -> Data? { var q = query; q[kSecReturnData as String] = true; var value: CFTypeRef?; guard SecItemCopyMatching(q as CFDictionary, &value) == errSecSuccess else { return nil }; return value as? Data }
    static func write(_ data: Data) throws {
        delete(); var q = query; q[kSecValueData as String] = data; q[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        guard SecItemAdd(q as CFDictionary, nil) == errSecSuccess else { throw SocialError.expired }
    }
    static func delete() { SecItemDelete(query as CFDictionary) }
}
