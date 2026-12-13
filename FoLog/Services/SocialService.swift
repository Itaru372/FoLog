import SwiftUI
import AuthenticationServices
import CryptoKit
import Security
import SwiftData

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
    case unavailable, expired, failed(Int)
    var errorDescription: String? { switch self {
    case .unavailable: "友だち機能はまだ使えません。自分のログはこのiPhoneで使えます。"
    case .expired: "もう一度ログインしてください。"
    case .failed(let code): code == 409 ? "この招待は使えません。新しいコードをもらってください。" : "接続できませんでした。少し待ってもう一度試してください。"
    } }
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

@Observable @MainActor final class SocialService {
    var friends: [FriendProfile] = []
    var cards: [FriendCard] = []
    var groups: [FriendGroup] = []
    var groupInvitations: [GroupInvitation] = []
    private var invitationsLoaded = false
    var incomingInvite: SocialInvite?
    private(set) var refreshFailed = false
    private(set) var hasLoadedFeed = false
    private(set) var profileSyncFailed = false
    private var initialProfileSync: Task<Void, Error>?
    private var savingProfile = false
    private var refreshVersion = UUID()
    private var reactionVersion = UUID()
    private(set) var ownReactions: [UUID: CardReaction] = [:]
    private(set) var reactingCardIDs = Set<UUID>()

    var errorMessage: String?
    var userID: UUID?
    var busy = false
    var inviteCode: String?
    // Remembered for each account on this iPhone; signing out forgets it.
    var sharePresence = false {
        didSet { if let userID, sharePresence != oldValue { defaults.set(sharePresence, forKey: Self.presenceKey(userID)) } }
    }
    private let defaults: UserDefaults
    private static func presenceKey(_ userID: UUID) -> String { "folog.sharePresence.\(userID.uuidString)" }
    private var presenceTask: Task<Void, Never>?
    private var presenceTaskID: UUID?
    private var presenceVersion: UInt64 = 0
    private var presenceHandledVersion: UInt64 = 0
    private var pendingActivity: SharedActivity?
    private var session: AuthSession?
    private var expiration = Date.distantPast
    private let webAuthentication = WebAuthentication()
    private var flushing: Task<Void, Never>?
    private var flushingID: UUID?
    private var flushVersion: UInt64 = 0
    private var flushedVersion: UInt64 = 0
    private var refreshingToken: Task<Data, Error>?
    private var withdrawing = Set<ShareIdentity>()
    private var withdrawingSessions = Set<UUID>()
    private var shareStatusCache: [ShareIdentity: SessionShareStatus] = [:]
    private var shareChecks: [ShareIdentity: UUID] = [:]
    private var signingOut = false
    private var storesSession = true
    private let sessionStore: any AuthSessionStore
    private let config: BackendConfig?
    private let transport: (URLRequest) async throws -> (Data, URLResponse)
    var available: Bool {
        #if LOCAL_ONLY
        return false
        #else
        return config != nil
        #endif
    }
    private static let emptySessionKey = "folog.sessionKnownEmpty"
    private static let pendingSessionDeletionKey = "folog.sessionDeletionPending"
    private let encoder: JSONEncoder = { let e = JSONEncoder(); e.dateEncodingStrategy = .iso8601; return e }()
    private let decoder: JSONDecoder = {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .custom { decoder in
            let text = try decoder.singleValueContainer().decode(String.self)
            guard let date = DateFormatCache.parseISO8601(text) else {
                throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "Invalid date"))
            }
            return date
        }; return d
    }()
    init(config: BackendConfig? = .bundled, defaults: UserDefaults = .standard, sessionStore: any AuthSessionStore = SecureStore(),
         transport: @escaping (URLRequest) async throws -> (Data, URLResponse) = { try await URLSession.shared.data(for: $0) }) {
        self.config = config
        self.defaults = defaults
        self.sessionStore = sessionStore
        self.transport = transport
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("--ui-test") || ProcessInfo.processInfo.arguments.contains("--design-preview") { return }
        #endif
        guard available else { return }
        if defaults.bool(forKey: Self.pendingSessionDeletionKey) {
            // A failed logout deletion must never restore the old session on launch.
            deleteStoredSession()
            return
        }
        // Avoid synchronous Keychain IPC on cold launch when the last state was already confirmed empty.
        guard !defaults.bool(forKey: Self.emptySessionKey) else { return }
        do {
            guard let data = try sessionStore.read() else {
                defaults.set(true, forKey: Self.emptySessionKey)
                return
            }
            let session = try decoder.decode(AuthSession.self, from: data)
            self.session = session; userID = session.user.id; expiration = Date(timeIntervalSince1970: session.expires_at ?? 0)
            sharePresence = defaults.bool(forKey: Self.presenceKey(session.user.id))
        } catch {
            // Leave the Keychain eligible for another read at the next launch.
        }
    }
    #if DEBUG
    func authenticateForTesting(userID: UUID, expiration: Date = .distantFuture) {
        self.userID = userID
        session = AuthSession(access_token: "test-token", refresh_token: "test-refresh", expires_at: expiration.timeIntervalSince1970, expires_in: 3600, user: .init(id: userID))
        self.expiration = expiration
        storesSession = false
        sharePresence = defaults.bool(forKey: Self.presenceKey(userID))
    }
    #endif
    func signInWithPasskey() async {
        guard !busy else { return }
        busy = true; errorMessage = nil; defer { busy = false }
        do {
            let data = try await authenticateWeb()
            try acceptAuth(data)
            await refresh()
        } catch {
            if (error as? ASWebAuthenticationSessionError)?.code != .canceledLogin { errorMessage = error.localizedDescription }
        }
    }
    func handleAuthenticationURL(_ url: URL) -> Bool { webAuthentication.handleCallback(url) }
    private func authenticateWeb(expectedUserID: UUID? = nil) async throws -> Data {
        guard available, let config, let webURL = config.webAuthURL else { throw SocialError.unavailable }
        let data = try await webAuthentication.signIn(at: webURL, reauthenticating: expectedUserID != nil)
        let candidate = try decoder.decode(AuthSession.self, from: data)
        guard !candidate.access_token.isEmpty, !candidate.refresh_token.isEmpty else { throw SocialError.expired }
        var validation = URLRequest(url: URL(string: config.url + "/auth/v1/user")!)
        validation.setValue(config.publishableKey, forHTTPHeaderField: "apikey")
        validation.setValue("Bearer \(candidate.access_token)", forHTTPHeaderField: "Authorization")
        validation.timeoutInterval = 20
        let (userData, response) = try await URLSession.shared.data(for: validation)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw SocialError.expired }
        let user = try decoder.decode(AuthSession.User.self, from: userData)
        guard user.id == candidate.user.id else { throw SocialError.expired }
        if let expectedUserID, user.id != expectedUserID { throw WebAuthenticationError.wrongAccount }
        return data
    }
    private func acceptAuth(_ data: Data) throws {
        let session = try decoder.decode(AuthSession.self, from: data)
        let switchedAccount = self.userID != nil && self.userID != session.user.id
        if switchedAccount {
            friends = []; cards = []; groups = []; groupInvitations = []; ownReactions = [:]; inviteCode = nil
            invitationsLoaded = false; hasLoadedFeed = false; refreshFailed = false; profileSyncFailed = false
            shareChecks.removeAll(); shareStatusCache.removeAll()
        }
        self.session = session; userID = session.user.id
        expiration = Date(timeIntervalSince1970: session.expires_at ?? Date.now.timeIntervalSince1970 + (session.expires_in ?? 3600))
        sharePresence = defaults.bool(forKey: Self.presenceKey(session.user.id))
        if storesSession {
            try sessionStore.write(try encoder.encode(session))
            defaults.set(false, forKey: Self.emptySessionKey)
            defaults.removeObject(forKey: Self.pendingSessionDeletionKey)
        }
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
                let data: Data
                do {
                    data = try await request("/auth/v1/token?grant_type=refresh_token", method: "POST", object: ["refresh_token": session.refresh_token], authorized: false)
                } catch SocialError.failed(let code) where [400, 401, 403].contains(code) {
                    if self.session?.refresh_token == session.refresh_token {
                        clearSession(); errorMessage = SocialError.expired.localizedDescription
                    }
                    throw SocialError.expired
                }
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
    private func request(_ path: String, method: String = "GET", object: [String: Any]? = nil, data: Data? = nil,
                         authorized: Bool = true, account: UUID? = nil, upsert: Bool = false) async throws -> Data {
        guard available, let config, let url = URL(string: config.url + path) else { throw SocialError.unavailable }
        var request = URLRequest(url: url); request.httpMethod = method; request.timeoutInterval = 20
        request.setValue(config.publishableKey, forHTTPHeaderField: "apikey")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if upsert { request.setValue("resolution=merge-duplicates", forHTTPHeaderField: "Prefer") }
        if authorized {
            if let account, session?.user.id != account { throw SocialError.expired }
            let token = try await accessToken()
            if let account, session?.user.id != account { throw SocialError.expired }
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        }
        if let data { request.httpBody = data } else if let object { request.httpBody = try JSONSerialization.data(withJSONObject: object) }
        let (body, response) = try await transport(request)
        guard let response = response as? HTTPURLResponse, (200..<300).contains(response.statusCode) else { throw SocialError.failed((response as? HTTPURLResponse)?.statusCode ?? 0) }
        return body
    }
    func refresh() async {
        guard let account = userID else { return }
        let version = UUID()
        refreshVersion = version
        await refreshProfile()
        guard userID == account, refreshVersion == version, !Task.isCancelled else { return }
        do {
            let reactionSnapshot = reactionVersion
            async let friendDataTask = request("/rest/v1/rpc/friend_list", method: "POST", object: [:])
            async let cardDataTask = request("/rest/v1/rpc/friend_cards", method: "POST", object: [:])
            async let groupDataTask = request("/rest/v1/rpc/group_list", method: "POST", object: [:])
            async let invitationDataTask: Data? = try? await request("/rest/v1/rpc/group_invitations", method: "POST", object: [:])

            let cardData = try await cardDataTask
            let newCards = try decoder.decode([FriendCard].self, from: cardData)
            var newReactions: [UUID: CardReaction] = [:]
            if !newCards.isEmpty {
                struct OwnReaction: Decodable { let card_id: UUID; let emoji: CardReaction }
                let ids = newCards.map { $0.id.uuidString }.joined(separator: ",")
                let data = try await request("/rest/v1/reactions?select=card_id,emoji&user_id=eq.\(account)&card_id=in.(\(ids))")
                for row in try decoder.decode([OwnReaction].self, from: data) { newReactions[row.card_id] = row.emoji }
            }
            let friendData = try await friendDataTask
            let groupData = try await groupDataTask
            let invitationData = await invitationDataTask
            guard userID == account, refreshVersion == version, !Task.isCancelled else { return }
            friends = try decoder.decode([FriendProfile].self, from: friendData)
            groups = try decoder.decode([FriendGroup].self, from: groupData)
            if let invitations = invitationData.flatMap({ try? decoder.decode([GroupInvitation].self, from: $0) }) { groupInvitations = invitations; invitationsLoaded = true }
            if reactionVersion == reactionSnapshot, reactingCardIDs.isEmpty {
                cards = newCards
                ownReactions = newReactions
            }
            hasLoadedFeed = true
            refreshFailed = false
        } catch {
            guard userID == account, refreshVersion == version, !Task.isCancelled else { return }
            refreshFailed = true
        }
    }
    func createInvite() async {
        do {
            let data = try await request("/rest/v1/rpc/create_invite", method: "POST", object: [:])
            inviteCode = try decoder.decode(String.self, from: data)
        } catch { errorMessage = error.localizedDescription }
    }
    private static let defaultServerProfile = LocalProfile(name: "ともだち", avatar: 0)

    private func writeProfile(_ profile: LocalProfile, account: UUID, onlyIfUnset: Bool = false) async throws {
        let initial = Self.defaultServerProfile
        let filter = onlyIfUnset ? "&display_name=eq.\(initial.name)&avatar=eq.\(initial.avatar)" : ""
        _ = try await request("/rest/v1/profiles?id=eq.\(account)\(filter)", method: "PATCH",
                              object: ["display_name": profile.name, "avatar": profile.avatar])
    }
    func refreshProfile() async {
        guard let account = userID else { return }
        do {
            try await syncInitialProfile()
            if userID == account, !Task.isCancelled { profileSyncFailed = false }
        } catch {
            if userID == account, !Task.isCancelled { profileSyncFailed = true }
        }
    }
    func syncInitialProfile(defaults: UserDefaults = .standard) async throws {
        guard let account = userID, !savingProfile, !LocalProfile.hasSavedProfile(userID: account, defaults: defaults) else { return }
        if let initialProfileSync { return try await initialProfileSync.value }
        let task = Task { try await self.importProfile(account: account, defaults: defaults) }
        initialProfileSync = task
        defer { initialProfileSync = nil }
        try await task.value
    }
    private func importProfile(account: UUID, defaults: UserDefaults) async throws {
        _ = try await request("/rest/v1/rpc/ensure_profile", method: "POST", object: [:])
        var profile = try await readProfile(account: account)
        guard userID == account, !LocalProfile.hasSavedProfile(userID: account, defaults: defaults) else { return }
        let local = LocalProfile.load(userID: nil, defaults: defaults)
        if profile == Self.defaultServerProfile, !local.name.isEmpty {
            try await writeProfile(local, account: account, onlyIfUnset: true)
            // A different device can finish editing the profile between the read and update.
            profile = try await readProfile(account: account)
        }
        if userID == account, !LocalProfile.hasSavedProfile(userID: account, defaults: defaults) {
            profile.save(userID: account, defaults: defaults)
        }
    }
    private func readProfile(account: UUID) async throws -> LocalProfile {
        struct RemoteProfile: Decodable { let display_name: String; let avatar: Int }
        let data = try await request("/rest/v1/profiles?id=eq.\(account)&select=display_name,avatar")
        guard let remote = try decoder.decode([RemoteProfile].self, from: data).first else { throw SocialError.expired }
        return LocalProfile(name: remote.display_name, avatar: remote.avatar)
    }
    func saveProfile(_ profile: LocalProfile, defaults: UserDefaults = .standard) async -> Bool {
        let sanitized = LocalProfile.sanitized(name: profile.name, avatar: profile.avatar)
        guard !sanitized.name.isEmpty, !savingProfile else { return false }
        let account = userID
        errorMessage = nil
        if let account {
            savingProfile = true
            defer { savingProfile = false }
            _ = try? await initialProfileSync?.value
            guard userID == account else { return false }
            do {
                _ = try await request("/rest/v1/rpc/ensure_profile", method: "POST", object: [:])
                try await writeProfile(sanitized, account: account)
            } catch { errorMessage = error.localizedDescription; return false }
            guard userID == account else { return false }
            profileSyncFailed = false
        }
        sanitized.save(userID: account, defaults: defaults)
        return true
    }
    func presence(activity: SharedActivity?) async {
        guard let account = userID else { return }
        pendingActivity = sharePresence ? activity : nil
        presenceVersion &+= 1
        let targetVersion = presenceVersion
        while let current = presenceTask {
            await current.value
            if userID != account || presenceHandledVersion >= targetVersion { return }
        }
        guard userID == account, presenceHandledVersion < targetVersion else { return }
        let taskID = UUID()
        let task = Task { [weak self] in
            defer {
                if self?.presenceTaskID == taskID {
                    self?.presenceTask = nil
                    self?.presenceTaskID = nil
                }
            }
            while let self, self.userID == account {
                let version = self.presenceVersion
                let value: Any = self.pendingActivity?.rawValue as Any? ?? NSNull()
                do { _ = try await self.request("/rest/v1/rpc/set_activity_presence", method: "POST", object: ["activity_code": value], account: account) }
                catch { /* Presence expires if the network is unavailable. */ }
                self.presenceHandledVersion = max(self.presenceHandledVersion, version)
                if version == self.presenceVersion { break }
            }
        }
        presenceTaskID = taskID
        presenceTask = task
        await task.value
    }
    func createGroup(name: String, emoji: String, friends: Set<UUID>) async -> UUID? {
        do {
            let data = try await request("/rest/v1/rpc/create_group", method: "POST", object: ["group_name": name.trimmingCharacters(in: .whitespacesAndNewlines), "group_emoji": emoji, "friend_ids": friends.map(\.uuidString)])
            let id = try decoder.decode(UUID.self, from: data)
            await refresh()
            return id
        } catch { errorMessage = error.localizedDescription; return nil }
    }
    func supportsCustomGroupEmoji() async -> Bool {
        guard userID != nil,
              let data = try? await request("/rest/v1/rpc/supports_custom_group_emoji", method: "POST", object: [:])
        else { return false }
        return (try? decoder.decode(Bool.self, from: data)) == true
    }
    func groupMembers(_ id: UUID) async throws -> [FriendProfile] {
        let data = try await request("/rest/v1/rpc/group_members", method: "POST", object: ["target_group": id.uuidString])
        return try decoder.decode([FriendProfile].self, from: data)
    }
    func createGroupInvite(_ id: UUID) async throws -> SocialInvite {
        let data = try await request("/rest/v1/rpc/create_group_invite", method: "POST", object: ["target_group": id.uuidString])
        return SocialInvite(kind: .group, code: try decoder.decode(String.self, from: data))
    }
    func accept(_ invite: SocialInvite) async -> Bool {
        errorMessage = nil
        do {
            let endpoint = invite.kind == .group ? "redeem_group_invite" : "redeem_invite"
            let data = try await request("/rest/v1/rpc/" + endpoint, method: "POST", object: ["invite_code": invite.code])
            guard try decoder.decode(Bool.self, from: data) else { throw SocialError.failed(409) }
            await refresh(); return true
        } catch { errorMessage = error.localizedDescription; return false }
    }
    func respond(to invitation: GroupInvitation, accept: Bool) async -> Bool {
        errorMessage = nil
        do {
            let data = try await request("/rest/v1/rpc/respond_group_invitation", method: "POST", object: ["target_group": invitation.group_id.uuidString, "accept": accept])
            guard try decoder.decode(Bool.self, from: data) else {
                invitationsLoaded = false
                await refresh()
                if invitationsLoaded {
                    errorMessage = groupInvitations.contains(where: { $0.group_id == invitation.group_id })
                        ? "グループの人数か参加できる数が上限です。" : "この招待は使えなくなりました。"
                } else { errorMessage = SocialError.failed(0).localizedDescription }
                return false
            }
            groupInvitations.removeAll { $0.group_id == invitation.group_id }
            await refresh(); return true
        } catch { errorMessage = error.localizedDescription; await refresh(); return false }
    }
    func leaveGroup(_ id: UUID) async -> Bool {
        do {
            _ = try await request("/rest/v1/rpc/leave_group", method: "POST", object: ["target_group": id.uuidString])
            await refresh(); return true
        } catch { errorMessage = error.localizedDescription; return false }
    }
    private func queuedCard(_ job: ShareJob) -> SharedCard? {
        try? decoder.decode(SharedCard.self, from: job.payload)
    }
    private func matches(_ job: ShareJob, identity: ShareIdentity) -> Bool {
        guard let card = queuedCard(job) else { return false }
        return card.user_id == identity.account && card.id == identity.sessionID
    }
    func shareStatus(_ identity: ShareIdentity, jobs: [ShareJob]) -> SessionShareStatus {
        if jobs.contains(where: { matches($0, identity: identity) }) { return .pending }
        return shareStatusCache[identity] ?? .checking
    }
    private func remoteCardIDs(_ identity: ShareIdentity) async throws -> [UUID] {
        try await remoteCardIDs(at: identity.cardPath, account: identity.account)
    }
    private func remoteCardIDs(at path: String, account: UUID) async throws -> [UUID] {
        struct CardRow: Decodable { let id: UUID }
        let data = try await request(path + "&select=id", account: account)
        return try decoder.decode([CardRow].self, from: data).map(\.id)
    }
    private func deleteRemoteCards(at path: String, account: UUID) async throws {
        _ = try await request(path, method: "DELETE", account: account)
        guard try await remoteCardIDs(at: path, account: account).isEmpty else { throw SocialError.failed(0) }
    }
    private func setShareStatus(_ status: SessionShareStatus, for identity: ShareIdentity) {
        shareChecks.removeValue(forKey: identity)
        shareStatusCache[identity] = status
    }
    private func localSession(_ id: UUID, in context: ModelContext) throws -> FocusSession? {
        var query = FetchDescriptor<FocusSession>(predicate: #Predicate { $0.id == id })
        query.fetchLimit = 1
        return try context.fetch(query).first
    }
    private func rememberShare(_ identity: ShareIdentity, in context: ModelContext) throws {
        guard let log = try localSession(identity.sessionID, in: context),
              log.shareOwnerIDs?.contains(identity.account) != true else { return }
        let previous = log.shareOwnerIDs
        log.shareOwnerIDs = (previous ?? []) + [identity.account]
        do { try context.save() } catch { log.shareOwnerIDs = previous; throw error }
    }
    func checkShareStatus(_ identity: ShareIdentity, context: ModelContext? = nil) async {
        guard userID == identity.account, !signingOut else { return }
        let revision = UUID()
        shareChecks[identity] = revision
        shareStatusCache[identity] = .checking
        var status: SessionShareStatus
        do { status = try await remoteCardIDs(identity).isEmpty ? .unshared : .shared }
        catch { status = .unavailable }
        guard userID == identity.account, shareChecks[identity] == revision, !Task.isCancelled else { return }
        if status == .shared, let context {
            do { try rememberShare(identity, in: context) }
            catch { status = .unavailable }
        }
        setShareStatus(status, for: identity)
    }
    func enqueue(_ session: FocusSession, identity: ShareIdentity, context: ModelContext) {
        guard available, userID == identity.account, session.id == identity.sessionID,
              !signingOut, !withdrawingSessions.contains(session.id),
              !withdrawing.contains(identity), let endedAt = session.endedAt else { return }
        do {
            let jobs = try context.fetch(FetchDescriptor<ShareJob>())
            guard !jobs.contains(where: { matches($0, identity: identity) }) else { return }
            let card = SharedCard(id: session.id, user_id: identity.account,
                                  duration_seconds: max(0, Int(session.activeSeconds.isFinite ? session.activeSeconds : 0)),
                                  subject: session.plannedSubject, completed_at: endedAt)
            let job = ShareJob(sessionID: identity.cardID, payload: try encoder.encode(card))
            context.insert(job)
            do { try context.save() }
            catch { context.delete(job); throw error }
            Task { await flush(context) }
        } catch { errorMessage = "共有の準備ができませんでした。" }
    }
    func flush(_ context: ModelContext) async {
        guard available, let account = userID, !signingOut else { return }
        flushVersion &+= 1
        let targetVersion = flushVersion
        while let current = flushing {
            await current.value
            if !available || userID != account || signingOut || flushedVersion >= targetVersion { return }
        }
        guard available, userID == account, !signingOut, flushedVersion < targetVersion else { return }
        let taskID = UUID()
        let task = Task { [weak self] in
            defer {
                if self?.flushingID == taskID {
                    self?.flushing = nil
                    self?.flushingID = nil
                }
            }
            while let self, self.userID == account && !self.signingOut {
                let version = self.flushVersion
                await self.performFlush(context, account: account)
                self.flushedVersion = max(self.flushedVersion, version)
                if version == self.flushVersion { break }
            }
        }
        flushingID = taskID
        flushing = task
        await task.value
    }
    private func performFlush(_ context: ModelContext, account: UUID) async {
        let jobs = (try? context.fetch(FetchDescriptor<ShareJob>())) ?? []
        var sent = false
        for job in jobs {
            guard userID == account, !signingOut else { return }
            guard let card = queuedCard(job), card.user_id == account else { continue }
            let identity = ShareIdentity(sessionID: card.id, account: account)
            guard !withdrawing.contains(identity) else { continue }
            do {
                try rememberShare(identity, in: context)
                let existing = try await remoteCardIDs(identity)
                guard userID == account, !signingOut else { return }
                guard !withdrawing.contains(identity) else { continue }
                if existing.isEmpty {
                    let upload = SharedCard(id: identity.cardID, user_id: account, duration_seconds: card.duration_seconds,
                                            subject: card.subject, completed_at: card.completed_at)
                    _ = try await request("/rest/v1/shared_cards", method: "POST", data: try encoder.encode(upload), account: account, upsert: true)
                }
                guard userID == account else { return }
                context.delete(job)
                try context.save()
                setShareStatus(.shared, for: identity)
                sent = true
            }
            catch SocialError.failed(let code) where (400..<500).contains(code) && ![401, 408, 429].contains(code) { continue }
            catch { return } // Keep the job queued; the log displays its pending state.
        }
        if sent { await refresh() }
    }
    @discardableResult func unshare(_ identity: ShareIdentity, context: ModelContext) async -> Bool {
        guard userID == identity.account, !signingOut, withdrawing.insert(identity).inserted else { return false }
        defer { withdrawing.remove(identity) }
        await flushing?.value
        guard userID == identity.account, !signingOut else { return false }
        do {
            let jobs = try context.fetch(FetchDescriptor<ShareJob>()).filter { matches($0, identity: identity) }
            try await deleteRemoteCards(at: identity.cardPath, account: identity.account)
            guard userID == identity.account, !signingOut else { return false }
            let log = try localSession(identity.sessionID, in: context)
            log?.shareOwnerIDs?.removeAll { $0 == identity.account }
            jobs.forEach { context.delete($0) }
            do { try context.save() } catch {
                context.rollback()
                throw error
            }
            setShareStatus(.unshared, for: identity)
            await refresh()
            return true
        } catch {
            if userID == identity.account { errorMessage = "共有を取り消せませんでした。接続してからもう一度試してください。" }
            return false
        }
    }
    // Before a log is deleted, nothing of it may stay with friends or wait to be sent.
    func withdrawShare(of log: FocusSession, context: ModelContext) async -> Bool {
        guard withdrawingSessions.insert(log.id).inserted else { return false }
        defer { withdrawingSessions.remove(log.id) }
        do {
            let queued = try context.fetch(FetchDescriptor<ShareJob>()).compactMap(queuedCard).filter { $0.id == log.id }
            let owners = Set((log.shareOwnerIDs ?? []) + queued.map(\.user_id))
            let account = userID
            if owners.contains(where: { $0 != account }) {
                errorMessage = "共有したアカウントでログインし、共有をやめてから削除してください。"
                return false
            }
            let needsLegacyCheck = log.shareHistoryTracked != true || log.shared
            if !needsLegacyCheck && owners.isEmpty { return true }
            guard let account else {
                errorMessage = "このログは共有状況の確認が必要です。ログインしてから削除してください。"
                return false
            }
            let identity = ShareIdentity(sessionID: log.id, account: account)
            guard available, await unshare(identity, context: context) else { return false }
            if !needsLegacyCheck { return true }

            // The current account's card being gone says nothing about older shares from other accounts.
            let data = try await request("/rest/v1/rpc/has_shared_log", method: "POST",
                                         object: ["target_log": log.id.uuidString], account: account)
            guard userID == account, !signingOut else { return false }
            if try decoder.decode(Bool.self, from: data) {
                errorMessage = "まだ共有されています。共有したアカウントで「共有したログ」を開き、共有を取り消してください。"
                return false
            }
            return true
        } catch {
            errorMessage = "共有状況を確認できませんでした。もう一度試してください。"
            return false
        }
    }
    func ownSharedCards(account: UUID, offset: Int, limit: Int) async throws -> [SharedCard] {
        let path = "/rest/v1/shared_cards?user_id=eq.\(account)&select=id,user_id,duration_seconds,subject,completed_at&order=completed_at.desc,id.desc&offset=\(offset)&limit=\(limit)"
        let data = try await request(path, account: account)
        return try decoder.decode([SharedCard].self, from: data)
    }
    func removeSharedCard(_ card: SharedCard, context: ModelContext) async -> Bool {
        let account = card.user_id
        guard userID == account, !signingOut else { return false }
        do {
            // Match both card ID formats and also cancel any queued retry for the same log.
            let logs = try context.fetch(FetchDescriptor<FocusSession>())
            let jobs = try context.fetch(FetchDescriptor<ShareJob>()).compactMap(queuedCard)
            let sessionIDs = logs.map(\.id) + jobs.filter { $0.user_id == account }.map(\.id)
            if let identity = sessionIDs.lazy.map({ ShareIdentity(sessionID: $0, account: account) })
                .first(where: { $0.sessionID == card.id || $0.cardID == card.id }) {
                return await unshare(identity, context: context)
            }
            let path = "/rest/v1/shared_cards?user_id=eq.\(account)&id=eq.\(card.id)"
            try await deleteRemoteCards(at: path, account: account)
            guard userID == account, !signingOut else { return false }
            await refresh()
            return true
        } catch {
            errorMessage = "共有を取り消せませんでした。もう一度試してください。"
            return false
        }
    }
    @discardableResult
    func react(_ card: FriendCard, with reaction: CardReaction, toggling: Bool = true) async throws -> Bool {
        guard let account = userID, account != card.user_id, reactingCardIDs.insert(card.id).inserted else { return false }
        defer { reactingCardIDs.remove(card.id) }
        let previous = ownReactions[card.id]
        let next = toggling && reaction == previous ? nil : reaction
        if next == previous { return false }
        reactionVersion = UUID()
        defer { reactionVersion = UUID() }
        if let next {
            _ = try await request("/rest/v1/reactions", method: "POST", object: ["card_id": card.id.uuidString, "user_id": account.uuidString, "emoji": next.rawValue], upsert: true)
        } else {
            let emoji = reaction.rawValue.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? reaction.rawValue
            _ = try await request("/rest/v1/reactions?card_id=eq.\(card.id)&user_id=eq.\(account)&emoji=eq.\(emoji)", method: "DELETE")
        }
        guard userID == account else { return false }
        ownReactions[card.id] = next
        if let index = cards.firstIndex(where: { $0.id == card.id }) {
            cards[index].reactions = max(0, cards[index].reactions + (previous == nil ? 1 : 0) - (next == nil ? 1 : 0))
        }
        return true
    }
    func block(_ friend: FriendProfile) async {
        do { _ = try await request("/rest/v1/rpc/block_friend", method: "POST", object: ["target_id": friend.id.uuidString]); await refresh() }
        catch { errorMessage = error.localizedDescription }
    }
    func blockedUsers() async throws -> [FriendProfile] {
        let data = try await request("/rest/v1/rpc/blocked_list", method: "POST", object: [:])
        return try decoder.decode([FriendProfile].self, from: data)
    }
    func unblock(_ user: FriendProfile) async -> Bool {
        errorMessage = nil
        do { _ = try await request("/rest/v1/rpc/unblock_user", method: "POST", object: ["target": user.id.uuidString]); await refresh(); return true }
        catch { errorMessage = error.localizedDescription; return false }
    }
    func report(_ friend: FriendProfile) async {
        guard let userID else { return }
        do { _ = try await request("/rest/v1/reports", method: "POST", object: ["reporter_id": userID.uuidString, "target_id": friend.id.uuidString, "reason": "プロフィール・交流についての報告"]); errorMessage = "報告を送信しました。" }
        catch { errorMessage = error.localizedDescription }
    }
    func signOut(context: ModelContext) async {
        guard let account = userID, !signingOut else { return }
        signingOut = true
        defer { signingOut = false }
        await flushing?.value
        await presence(activity: nil)
        _ = try? await request("/auth/v1/logout?scope=local", method: "POST", object: [:], account: account)
        guard userID == account else { return }
        clearSession()
        defaults.removeObject(forKey: Self.presenceKey(account))
        do {
            let jobs = try context.fetch(FetchDescriptor<ShareJob>())
            let pending = jobs.filter { queuedCard($0)?.user_id == account }
            for job in pending {
                if let card = queuedCard(job) {
                    try rememberShare(ShareIdentity(sessionID: card.id, account: account), in: context)
                }
            }
            pending.forEach { context.delete($0) }
            try context.save()
        } catch { context.rollback() }
    }
    private func deleteStoredSession() {
        defaults.set(true, forKey: Self.pendingSessionDeletionKey)
        guard sessionStore.delete() else { return }
        defaults.set(true, forKey: Self.emptySessionKey)
        defaults.removeObject(forKey: Self.pendingSessionDeletionKey)
    }
    private func clearSession() {
        if storesSession { deleteStoredSession() }
        session = nil; userID = nil; friends = []; cards = []; groups = []; groupInvitations = []; ownReactions = [:]; inviteCode = nil; incomingInvite = nil; sharePresence = false
        invitationsLoaded = false; refreshFailed = false; hasLoadedFeed = false; profileSyncFailed = false
        shareChecks.removeAll(); shareStatusCache.removeAll()
    }
    func deleteAccount(context: ModelContext) async -> Bool {
        guard let expectedUserID = userID, !busy else { return false }
        busy = true; errorMessage = nil; defer { busy = false }
        do {
            let data = try await authenticateWeb(expectedUserID: expectedUserID)
            try acceptAuth(data)
            _ = try await request("/functions/v1/delete-account", method: "POST", object: [:])
            await signOut(context: context)
            if let logs = try? context.fetch(FetchDescriptor<FocusSession>()) {
                for log in logs where log.shareOwnerIDs?.contains(expectedUserID) == true {
                    log.shareOwnerIDs?.removeAll { $0 == expectedUserID }
                }
                do { try context.save() } catch { context.rollback() }
            }
            return true
        } catch {
            if (error as? ASWebAuthenticationSessionError)?.code != .canceledLogin { errorMessage = error.localizedDescription }
            return false
        }
    }
}
private enum DateFormatCache {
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
