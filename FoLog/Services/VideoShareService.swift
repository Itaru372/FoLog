import Foundation
import Observation

@MainActor protocol VideoShareSessionProviding: AnyObject {
    var available: Bool { get }
    var userID: UUID? { get }
    var backendConfig: BackendConfig? { get }
    func currentAccessToken(for account: UUID) async throws -> String
}

extension SocialService: VideoShareSessionProviding {}

@Observable @MainActor final class VideoShareService {
    private(set) var supported = false
    private(set) var incomingShares: [IncomingVideoShare] = []
    private(set) var outgoingShares: [OutgoingVideoShare] = []
    private(set) var receivedClips: [ReceivedVideoClip] = []
    var busy = false
    var errorMessage: String?

    #if DEBUG
    struct PreviewMedia { let video: URL; let thumbnail: URL? }
    @ObservationIgnored private var previewing = false
    @ObservationIgnored private var previewMedia: [UUID: PreviewMedia] = [:]
    @ObservationIgnored private var previewSourceMedia: PreviewMedia?
    #endif

    private let session: any VideoShareSessionProviding
    private let keyStore: any VideoShareKeyStore
    private let clipStore: ReceivedClipStore
    private let defaults: UserDefaults
    private static let cleanupKey = "pendingReceivedClipCleanup"
    private let compressor: any VideoShareCompressing
    private let transport: (URLRequest) async throws -> (Data, URLResponse)

    private let encoder: JSONEncoder = {
        let e = JSONEncoder()
        e.dateEncodingStrategy = .iso8601
        return e
    }()
    private let decoder: JSONDecoder = {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .custom { decoder in
            let text = try decoder.singleValueContainer().decode(String.self)
            guard let date = DateFormatCache.parseISO8601(text) else {
                throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "Invalid date"))
            }
            return date
        }
        return d
    }()

    init(
        session: any VideoShareSessionProviding,
        keyStore: any VideoShareKeyStore = KeychainVideoShareKeyStore(),
        clipStore: ReceivedClipStore = ReceivedClipStore(),
        defaults: UserDefaults = .standard,
        compressor: any VideoShareCompressing = VideoShareCompressor(),
        transport: @escaping (URLRequest) async throws -> (Data, URLResponse) = { try await URLSession.shared.data(for: $0) }
    ) {
        self.defaults = defaults
        self.session = session
        self.keyStore = keyStore
        self.clipStore = clipStore
        self.compressor = compressor
        self.transport = transport
        loadLocalReceivedClips()
    }

    func loadLocalReceivedClips() {
        for id in pendingCleanup {
            do { try clearLocalAccountData(for: id) }
            catch { continue }
        }
        if let account = session.userID, pendingCleanup.contains(account) {
            receivedClips = []
            return
        }
        #if DEBUG
        if previewing { return }
        #endif
        guard let account = session.userID else {
            receivedClips = []
            return
        }
        receivedClips = clipStore.list(for: account)
    }

    private func requireSession() throws -> (account: UUID, config: BackendConfig) {
        guard session.available, let config = session.backendConfig else { throw VideoShareError.unavailable }
        guard let account = session.userID else { throw SocialError.expired }
        return (account, config)
    }

    private func validatedSignedURL(_ raw: String, config: BackendConfig) throws -> URL {
        guard let url = URL(string: raw),
              url.scheme == "https",
              let expectedHost = URL(string: config.url)?.host,
              url.host?.lowercased() == expectedHost.lowercased()
        else {
            throw VideoShareError.invalidResponse
        }
        return url
    }

    private func authedRequest(
        _ path: String,
        method: String = "POST",
        body: [String: Any]? = nil,
        account: UUID,
        config: BackendConfig
    ) async throws -> Data {
        guard let url = URL(string: config.url + path) else { throw VideoShareError.unavailable }
        let token = try await session.currentAccessToken(for: account)
        var req = URLRequest(url: url)
        req.httpMethod = method
        req.timeoutInterval = 30
        req.setValue(config.publishableKey, forHTTPHeaderField: "apikey")
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if let body {
            req.httpBody = try JSONSerialization.data(withJSONObject: body)
        }
        let (data, response) = try await transport(req)
        guard let http = response as? HTTPURLResponse else { throw VideoShareError.failed(0) }
        guard (200..<300).contains(http.statusCode) else {
            throw mapServerError(statusCode: http.statusCode, body: data)
        }
        return data
    }

    private func mapServerError(statusCode: Int, body: Data) -> VideoShareError {
        struct ErrorEnvelope: Decodable { let error: String? }
        let code = (try? decoder.decode(ErrorEnvelope.self, from: body))?.error
        switch code {
        case "not_friends": return .notFriends
        case "recipient_key_missing": return .recipientKeyMissing
        case "recipient_key_mismatch": return .keyMismatch
        case "share_expired", "upload_expired": return .expired
        case "sender_active_limit", "sender_daily_limit", "recipient_inbox_limit", "download_limit_exceeded":
            return .rateLimited
        case "share_not_available", "invalid_share_state", "share_not_found":
            return .shareUnavailable
        default:
            if statusCode == 403 { return .notFriends }
            if statusCode == 410 { return .expired }
            if statusCode == 429 { return .rateLimited }
            return .failed(statusCode)
        }
    }

    func checkSupport() async -> Bool {
        guard let (account, config) = try? requireSession() else {
            supported = false
            return false
        }
        do {
            let data = try await authedRequest("/rest/v1/rpc/supports_video_shares", body: [:], account: account, config: config)
            let ok = (try? decoder.decode(Bool.self, from: data)) == true
            if session.userID == account { supported = ok }
            return ok
        } catch {
            if session.userID == account { supported = false }
            return false
        }
    }

    func ensureLocalKeyRegistered() async throws -> StoredVideoShareKey {
        let (account, config) = try requireSession()
        let key: StoredVideoShareKey
        if let existing = try keyStore.read(for: account) {
            key = existing
        } else {
            let created = StoredVideoShareKey()
            try keyStore.write(created, for: account)
            key = created
        }
        _ = try await authedRequest(
            "/rest/v1/rpc/upsert_video_share_key",
            body: [
                "p_key_id": key.keyID.uuidString.lowercased(),
                "p_public_key": key.publicKeyBase64URL
            ],
            account: account,
            config: config
        )
        return key
    }

    private func fetchFriendKey(friendID: UUID, account: UUID, config: BackendConfig) async throws -> VideoSharePublicKey {
        let data = try await authedRequest(
            "/rest/v1/rpc/friend_video_share_key",
            body: ["target_friend": friendID.uuidString.lowercased()],
            account: account,
            config: config
        )
        let keys = try decoder.decode([VideoSharePublicKey].self, from: data)
        guard let key = keys.first else { throw VideoShareError.recipientKeyMissing }
        return key
    }

    func refresh() async throws {
        loadLocalReceivedClips()
        let (account, config) = try requireSession()
        async let incomingData = authedRequest("/rest/v1/rpc/incoming_video_shares", body: [:], account: account, config: config)
        async let outgoingData = authedRequest("/rest/v1/rpc/outgoing_video_shares", body: [:], account: account, config: config)

        let incoming = try decoder.decode([IncomingVideoShare].self, from: await incomingData)
        let outgoing = try decoder.decode([OutgoingVideoShare].self, from: await outgoingData)
        let localClips = clipStore.list(for: account)
        let savedIDs = Set(localClips.map(\.id))

        var visibleIncoming: [IncomingVideoShare] = []
        for item in incoming {
            if savedIDs.contains(item.id) {
                // Local save already succeeded on an earlier attempt; finish cloud deletion.
                _ = try? await confirmReceived(shareID: item.id, account: account, config: config)
            } else {
                visibleIncoming.append(item)
            }
        }

        guard session.userID == account else { return }
        incomingShares = visibleIncoming
        outgoingShares = outgoing
        receivedClips = localClips
        errorMessage = nil
    }

    func sendVideo(
        fileURL: URL,
        to recipientID: UUID,
        subject: Subject,
        caption: String = "",
        recordedAt: Date = .now
    ) async throws -> OutgoingVideoShare {
        #if DEBUG
        if previewing { return try await previewSend(to: recipientID, subject: subject) }
        #endif
        let (account, config) = try requireSession()
        guard recipientID != account else { throw VideoShareError.notFriends }
        busy = true
        errorMessage = nil
        defer { busy = false }

        let recipientKey = try await fetchFriendKey(friendID: recipientID, account: account, config: config)
        let compressed = try await compressor.compress(sourceURL: fileURL)
        defer { try? FileManager.default.removeItem(at: compressed.fileURL) }

        try await SharedVideoSafety.check(compressed.fileURL)
        let mp4Data: Data
        do {
            mp4Data = try Data(contentsOf: compressed.fileURL)
        } catch {
            throw VideoShareError.compressionFailed
        }

        let shareID = UUID()
        let metadata = VideoShareEncryptedMetadata.sanitized(
            caption: caption,
            subject: subject.sharedRawValue,
            recordedAt: recordedAt,
            durationMs: compressed.durationMs
        )
        let envelope = try VideoShareCrypto.encrypt(
            mp4Data: mp4Data,
            metadata: metadata,
            shareID: shareID,
            senderID: account,
            recipientID: recipientID,
            recipientKeyID: recipientKey.key_id,
            recipientPublicKeyBase64URL: recipientKey.public_key
        )

        struct CreateResponse: Decodable {
            let share_id: UUID
            let upload_url: String
            let expires_at: Date
        }
        let createData = try await authedRequest(
            "/functions/v1/video-shares",
            body: [
                "action": "create",
                "share_id": shareID.uuidString.lowercased(),
                "recipient_id": recipientID.uuidString.lowercased(),
                "recipient_key_id": recipientKey.key_id.uuidString.lowercased(),
                "ephemeral_public_key": envelope.ephemeralPublicKeyBase64URL,
                "ciphertext_bytes": envelope.ciphertext.count,
                "duration_ms": compressed.durationMs,
                "subject": metadata.subject
            ],
            account: account,
            config: config
        )
        let created: CreateResponse
        do {
            created = try decoder.decode(CreateResponse.self, from: createData)
        } catch {
            throw VideoShareError.invalidResponse
        }

        do {
            let uploadURL = try validatedSignedURL(created.upload_url, config: config)
            var putRequest = URLRequest(url: uploadURL)
            putRequest.httpMethod = "PUT"
            putRequest.timeoutInterval = 60
            putRequest.setValue("application/octet-stream", forHTTPHeaderField: "Content-Type")
            putRequest.httpBody = envelope.ciphertext
            let (_, uploadResponse) = try await transport(putRequest)
            guard let http = uploadResponse as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
                throw VideoShareError.failed((uploadResponse as? HTTPURLResponse)?.statusCode ?? 0)
            }

            struct CommitResponse: Decodable {
                let share_id: UUID
                let recipient_id: UUID
                let committed_at: Date
                let expires_at: Date
            }
            let commitData = try await authedRequest(
                "/functions/v1/video-shares",
                body: [
                    "action": "commit",
                    "share_id": shareID.uuidString.lowercased()
                ],
                account: account,
                config: config
            )
            let committed = try decoder.decode(CommitResponse.self, from: commitData)
            let outgoing = OutgoingVideoShare(
                id: committed.share_id,
                recipient_id: committed.recipient_id,
                recipient_display_name: "",
                recipient_avatar: 0,
                ciphertext_bytes: envelope.ciphertext.count,
                duration_ms: compressed.durationMs,
                subject: metadata.subject,
                status: "available",
                created_at: committed.committed_at,
                committed_at: committed.committed_at,
                expires_at: committed.expires_at
            )
            if session.userID == account {
                outgoingShares.removeAll { $0.id == outgoing.id }
                outgoingShares.insert(outgoing, at: 0)
            }
            return outgoing
        } catch {
            // Cancel the pending upload slot best-effort so quotas and Storage stay clean.
            _ = try? await authedRequest(
                "/functions/v1/video-shares",
                body: ["action": "cancel", "share_id": shareID.uuidString.lowercased()],
                account: account,
                config: config
            )
            if let videoError = error as? VideoShareError {
                errorMessage = VideoShareError.userMessage(for: videoError)
                throw videoError
            }
            errorMessage = VideoShareError.userMessage(for: error)
            throw error
        }
    }

    func receive(_ share: IncomingVideoShare) async throws -> ReceivedVideoClip {
        #if DEBUG
        if previewing { return try await previewReceive(share) }
        #endif
        let (account, config) = try requireSession()
        if let existing = clipStore.clip(shareID: share.id, for: account) {
            _ = try? await confirmReceived(shareID: share.id, account: account, config: config)
            if session.userID == account {
                incomingShares.removeAll { $0.id == share.id }
                receivedClips = clipStore.list(for: account)
            }
            return existing
        }

        guard let localKey = try keyStore.read(for: account), localKey.keyID == share.recipient_key_id else {
            throw VideoShareError.keyMismatch
        }

        busy = true
        errorMessage = nil
        defer { busy = false }

        struct DownloadResponse: Decodable {
            let download_url: String
            let share: IncomingShareMeta
        }
        struct IncomingShareMeta: Decodable {
            let id: UUID
            let sender_id: UUID
            let recipient_key_id: UUID
            let ephemeral_public_key: String
            let ciphertext_bytes: Int
        }

        let downloadMetaData = try await authedRequest(
            "/functions/v1/video-shares",
            body: ["action": "download", "share_id": share.id.uuidString.lowercased()],
            account: account,
            config: config
        )
        let downloadMeta: DownloadResponse
        do {
            downloadMeta = try decoder.decode(DownloadResponse.self, from: downloadMetaData)
        } catch {
            throw VideoShareError.invalidResponse
        }
        guard downloadMeta.share.id == share.id,
              downloadMeta.share.sender_id == share.sender_id,
              downloadMeta.share.recipient_key_id == localKey.keyID
        else {
            throw VideoShareError.keyMismatch
        }

        let downloadURL = try validatedSignedURL(downloadMeta.download_url, config: config)
        var getRequest = URLRequest(url: downloadURL)
        getRequest.httpMethod = "GET"
        getRequest.timeoutInterval = 60
        let (ciphertext, getResponse) = try await transport(getRequest)
        guard let http = getResponse as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
            throw VideoShareError.failed((getResponse as? HTTPURLResponse)?.statusCode ?? 0)
        }
        guard ciphertext.count == downloadMeta.share.ciphertext_bytes else {
            throw VideoShareError.decryptionFailed
        }

        let decrypted = try VideoShareCrypto.decrypt(
            ciphertext: ciphertext,
            shareID: share.id,
            senderID: share.sender_id,
            recipientID: account,
            recipientKey: localKey,
            ephemeralPublicKeyBase64URL: downloadMeta.share.ephemeral_public_key
        )
        let clip = try await clipStore.save(
            share: share,
            metadata: decrypted.metadata,
            mp4Data: decrypted.mp4Data,
            account: account
        )

        // Never fail a completed local save because of a transient confirm error;
        // refresh() will retry confirm_received for already-saved clip IDs.
        _ = try? await confirmReceived(shareID: share.id, account: account, config: config)

        if session.userID == account {
            incomingShares.removeAll { $0.id == share.id }
            receivedClips = clipStore.list(for: account)
        }
        return clip
    }

    private func confirmReceived(shareID: UUID, account: UUID, config: BackendConfig) async throws {
        _ = try await authedRequest(
            "/functions/v1/video-shares",
            body: ["action": "confirm_received", "share_id": shareID.uuidString.lowercased()],
            account: account,
            config: config
        )
    }

    func cancelOutgoingShare(_ shareID: UUID) async throws {
        #if DEBUG
        if previewing { outgoingShares.removeAll { $0.id == shareID }; return }
        #endif
        let (account, config) = try requireSession()
        _ = try await authedRequest(
            "/functions/v1/video-shares",
            body: ["action": "cancel", "share_id": shareID.uuidString.lowercased()],
            account: account,
            config: config
        )
        if session.userID == account {
            outgoingShares.removeAll { $0.id == shareID }
        }
    }

    func deleteReceivedClip(_ shareID: UUID) throws {
        #if DEBUG
        if previewing { previewMedia[shareID] = nil; receivedClips.removeAll { $0.id == shareID }; return }
        #endif
        guard let account = session.userID else { throw SocialError.expired }
        try clipStore.delete(shareID: shareID, for: account)
        receivedClips = clipStore.list(for: account)
    }

    func videoURL(for clip: ReceivedVideoClip) -> URL? {
        #if DEBUG
        if let media = previewMedia[clip.id] { return media.video }
        #endif
        guard let account = session.userID else { return nil }
        return clipStore.videoURL(for: clip, account: account)
    }

    func thumbnailURL(for clip: ReceivedVideoClip) -> URL? {
        #if DEBUG
        if let media = previewMedia[clip.id] { return media.thumbnail }
        #endif
        guard let account = session.userID else { return nil }
        return clipStore.thumbnailURL(for: clip, account: account)
    }

    // Signing out hides what was on screen; saved clips and keys stay for the next sign-in.
    func resetDisplayedState() {
        supported = false
        incomingShares = []
        outgoingShares = []
        receivedClips = []
        errorMessage = nil
        busy = false
    }

    #if DEBUG
    // Design review only: real files from ClipPreviewFixture, no network.
    func installDesignPreview(
        incoming: [IncomingVideoShare],
        outgoing: [OutgoingVideoShare],
        received: [(clip: ReceivedVideoClip, media: PreviewMedia)],
        source: PreviewMedia?
    ) {
        previewing = true
        supported = true
        incomingShares = incoming
        outgoingShares = outgoing
        receivedClips = received.map(\.clip)
        previewMedia = Dictionary(uniqueKeysWithValues: received.map { ($0.clip.id, $0.media) })
        previewSourceMedia = source
    }

    private func previewReceive(_ share: IncomingVideoShare) async throws -> ReceivedVideoClip {
        busy = true
        defer { busy = false }
        try await Task.sleep(for: .milliseconds(900))
        guard let media = previewSourceMedia else { throw VideoShareError.shareUnavailable }
        let clip = ReceivedVideoClip(
            id: share.id, senderID: share.sender_id, senderDisplayName: share.sender_display_name,
            senderAvatar: share.sender_avatar, subject: share.subject, caption: "",
            durationMs: share.duration_ms, recordedAt: share.committed_at ?? .now, receivedAt: .now,
            videoFile: media.video.lastPathComponent, thumbnailFile: media.thumbnail?.lastPathComponent
        )
        previewMedia[clip.id] = media
        incomingShares.removeAll { $0.id == share.id }
        receivedClips.insert(clip, at: 0)
        return clip
    }

    private func previewSend(to recipientID: UUID, subject: Subject) async throws -> OutgoingVideoShare {
        busy = true
        defer { busy = false }
        try await Task.sleep(for: .milliseconds(1200))
        let outgoing = OutgoingVideoShare(
            id: UUID(), recipient_id: recipientID, recipient_display_name: "", recipient_avatar: 0,
            ciphertext_bytes: 0, duration_ms: 10_000, subject: subject.sharedRawValue, status: "available",
            created_at: .now, committed_at: .now, expires_at: .now.addingTimeInterval(86_400)
        )
        outgoingShares.insert(outgoing, at: 0)
        return outgoing
    }
    #endif

    private var pendingCleanup: Set<UUID> {
        get { Set((defaults.stringArray(forKey: Self.cleanupKey) ?? []).compactMap(UUID.init(uuidString:))) }
        set { defaults.set(newValue.map(\.uuidString), forKey: Self.cleanupKey) }
    }

    func clearLocalAccountData(for account: UUID) throws {
        pendingCleanup.insert(account)
        try clipStore.deleteAll(for: account)
        guard keyStore.delete(for: account) else { throw CocoaError(.fileWriteUnknown) }
        pendingCleanup.remove(account)
        if session.userID == account || session.userID == nil {
            incomingShares = []
            outgoingShares = []
            receivedClips = []
        }
    }
}
