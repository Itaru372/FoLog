import AVFoundation
import CoreImage
import Foundation
import XCTest
@testable import FoLog

private final class InMemoryVideoShareKeyStore: VideoShareKeyStore, @unchecked Sendable {
    private let lock = NSLock()
    private var storage: [UUID: StoredVideoShareKey] = [:]

    func read(for account: UUID) throws -> StoredVideoShareKey? {
        lock.lock()
        defer { lock.unlock() }
        return storage[account]
    }

    func write(_ key: StoredVideoShareKey, for account: UUID) throws {
        lock.lock()
        defer { lock.unlock() }
        storage[account] = key
    }

    var failDeletion = false

    func delete(for account: UUID) -> Bool {
        if failDeletion { return false }
        lock.lock()
        defer { lock.unlock() }
        storage.removeValue(forKey: account)
        return true
    }
}

private final class StubVideoShareCompressor: VideoShareCompressing, @unchecked Sendable {
    let result: CompressedShareVideo

    init(fileURL: URL, durationMs: Int = 8_000) throws {
        let size = (try fileURL.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
        result = CompressedShareVideo(fileURL: fileURL, durationMs: durationMs, byteSize: size)
    }

    func compress(sourceURL: URL) async throws -> CompressedShareVideo {
        let copyURL = URL.temporaryDirectory.appending(path: "FoLog-StubCompress-\(UUID().uuidString).mp4")
        try FileManager.default.copyItem(at: result.fileURL, to: copyURL)
        return CompressedShareVideo(fileURL: copyURL, durationMs: result.durationMs, byteSize: result.byteSize)
    }
}

@MainActor private final class MockVideoShareSession: VideoShareSessionProviding {
    var available: Bool
    var userID: UUID?
    var backendConfig: BackendConfig?

    init(available: Bool = true, userID: UUID? = UUID(), backendConfig: BackendConfig? = BackendConfig(url: "https://example.supabase.co", publishableKey: "test-key", webAuthURL: nil)) {
        self.available = available
        self.userID = userID
        self.backendConfig = backendConfig
    }

    func currentAccessToken(for account: UUID) async throws -> String {
        guard userID == account else { throw SocialError.expired }
        return "token-\(account.uuidString.lowercased())"
    }
}

final class VideoShareTests: XCTestCase {
    private func makeSyntheticVideo(durationSeconds: Double, width: Int = 720, height: Int = 1280, frameCount: Int = 12) async throws -> URL {
        let url = URL.temporaryDirectory.appending(path: "FoLog-TestSrc-\(UUID().uuidString).mp4")
        let writer = try AVAssetWriter(outputURL: url, fileType: .mp4)
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264,
            AVVideoWidthKey: width,
            AVVideoHeightKey: height,
            AVVideoCompressionPropertiesKey: [AVVideoAverageBitRateKey: 1_200_000]
        ])
        input.expectsMediaDataInRealTime = false
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(
            assetWriterInput: input,
            sourcePixelBufferAttributes: [
                kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
                kCVPixelBufferWidthKey as String: width,
                kCVPixelBufferHeightKey as String: height,
                kCVPixelBufferIOSurfacePropertiesKey as String: [:]
            ]
        )
        XCTAssertTrue(writer.canAdd(input))
        writer.add(input)
        XCTAssertTrue(writer.startWriting())
        writer.startSession(atSourceTime: .zero)

        let ciContext = CIContext()
        let pool = try XCTUnwrap(adaptor.pixelBufferPool)
        let step = durationSeconds / Double(max(1, frameCount))
        for index in 0..<frameCount {
            while !input.isReadyForMoreMediaData {
                try await Task.sleep(for: .milliseconds(5))
            }
            var buffer: CVPixelBuffer?
            XCTAssertEqual(CVPixelBufferPoolCreatePixelBuffer(nil, pool, &buffer), kCVReturnSuccess)
            let pixel = try XCTUnwrap(buffer)
            let red = CGFloat(index) / CGFloat(max(1, frameCount))
            let color = CIImage(color: .init(red: red, green: 0.35, blue: 0.85))
                .cropped(to: CGRect(x: 0, y: 0, width: width, height: height))
            ciContext.render(color, to: pixel)
            let pts = CMTime(seconds: Double(index) * step, preferredTimescale: 600)
            XCTAssertTrue(adaptor.append(pixel, withPresentationTime: pts))
        }
        writer.endSession(atSourceTime: CMTime(seconds: durationSeconds, preferredTimescale: 600))
        input.markAsFinished()
        await withCheckedContinuation { continuation in
            writer.finishWriting { continuation.resume() }
        }
        XCTAssertEqual(writer.status, .completed)
        return url
    }

    @MainActor func testCleanupRetriesAllAccountsAfterKeyDeletionFailure() throws {
        let suite = UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let keys = InMemoryVideoShareKeyStore()
        let store = ReceivedClipStore(baseDirectory: URL.temporaryDirectory.appending(path: suite))
        let service = VideoShareService(session: MockVideoShareSession(), keyStore: keys,
                                        clipStore: store, defaults: defaults)
        let accounts = [UUID(), UUID()]
        keys.failDeletion = true
        for account in accounts {
            try keys.write(StoredVideoShareKey(), for: account)
            XCTAssertThrowsError(try service.clearLocalAccountData(for: account))
        }
        keys.failDeletion = false
        service.loadLocalReceivedClips()
        for account in accounts { XCTAssertNil(try keys.read(for: account)) }
    }

    func testCryptoRoundTripAndTamperRejection() throws {
        let sender = UUID()
        let recipient = UUID()
        let shareID = UUID()
        let recipientKey = StoredVideoShareKey()
        let wrongKey = StoredVideoShareKey()
        let payload = Data("synthetic-mp4-bytes-\(UUID().uuidString)".utf8)
        let meta = VideoShareEncryptedMetadata.sanitized(
            caption: "  English practice  ",
            subject: "english",
            recordedAt: Date(timeIntervalSince1970: 1_766_500_000),
            durationMs: 9_200
        )

        let encrypted = try VideoShareCrypto.encrypt(
            mp4Data: payload,
            metadata: meta,
            shareID: shareID,
            senderID: sender,
            recipientID: recipient,
            recipientKeyID: recipientKey.keyID,
            recipientPublicKeyBase64URL: recipientKey.publicKeyBase64URL
        )
        XCTAssertEqual(encrypted.ephemeralPublicKeyBase64URL.count, 87)
        XCTAssertTrue(encrypted.ephemeralPublicKeyBase64URL.hasPrefix("B"))

        let decrypted = try VideoShareCrypto.decrypt(
            ciphertext: encrypted.ciphertext,
            shareID: shareID,
            senderID: sender,
            recipientID: recipient,
            recipientKey: recipientKey,
            ephemeralPublicKeyBase64URL: encrypted.ephemeralPublicKeyBase64URL
        )
        XCTAssertEqual(decrypted.mp4Data, payload)
        XCTAssertEqual(decrypted.metadata.caption, "English practice")
        XCTAssertEqual(decrypted.metadata.subject, "english")
        XCTAssertEqual(decrypted.metadata.durationMs, 9_200)

        var tampered = encrypted.ciphertext
        tampered[tampered.count - 1] ^= 0x01
        XCTAssertThrowsError(try VideoShareCrypto.decrypt(
            ciphertext: tampered,
            shareID: shareID,
            senderID: sender,
            recipientID: recipient,
            recipientKey: recipientKey,
            ephemeralPublicKeyBase64URL: encrypted.ephemeralPublicKeyBase64URL
        ))

        XCTAssertThrowsError(try VideoShareCrypto.decrypt(
            ciphertext: encrypted.ciphertext,
            shareID: shareID,
            senderID: sender,
            recipientID: recipient,
            recipientKey: wrongKey,
            ephemeralPublicKeyBase64URL: encrypted.ephemeralPublicKeyBase64URL
        ))

        XCTAssertThrowsError(try VideoShareCrypto.decrypt(
            ciphertext: encrypted.ciphertext,
            shareID: UUID(),
            senderID: sender,
            recipientID: recipient,
            recipientKey: recipientKey,
            ephemeralPublicKeyBase64URL: encrypted.ephemeralPublicKeyBase64URL
        ))

        XCTAssertThrowsError(try VideoShareCrypto.decrypt(
            ciphertext: encrypted.ciphertext,
            shareID: shareID,
            senderID: UUID(),
            recipientID: recipient,
            recipientKey: recipientKey,
            ephemeralPublicKeyBase64URL: encrypted.ephemeralPublicKeyBase64URL
        ))

        XCTAssertThrowsError(try VideoShareCrypto.decrypt(
            ciphertext: encrypted.ciphertext,
            shareID: shareID,
            senderID: sender,
            recipientID: UUID(),
            recipientKey: recipientKey,
            ephemeralPublicKeyBase64URL: encrypted.ephemeralPublicKeyBase64URL
        ))

        XCTAssertThrowsError(try VideoShareCrypto.parseEnvelope(Data("BAD!\u{01}\u{00}\u{00}\u{00}\u{02}{}".utf8)))
    }

    func testCompressorFitsLongVideoIntoTenSecondsWithoutAudio() async throws {
        let source = try await makeSyntheticVideo(durationSeconds: 12.0, width: 720, height: 1280, frameCount: 24)
        defer { try? FileManager.default.removeItem(at: source) }

        let compressed = try await VideoShareCompressor.compress(sourceURL: source)
        defer { try? FileManager.default.removeItem(at: compressed.fileURL) }

        XCTAssertLessThanOrEqual(compressed.byteSize, VideoShareLimits.maxPlaintextBytes)
        XCTAssertLessThanOrEqual(compressed.durationMs, 10_100)

        let asset = AVURLAsset(url: compressed.fileURL)
        let duration = try await asset.load(.duration).seconds
        let videoTracks = try await asset.loadTracks(withMediaType: .video)
        let audioTracks = try await asset.loadTracks(withMediaType: .audio)
        XCTAssertFalse(videoTracks.isEmpty)
        XCTAssertTrue(audioTracks.isEmpty)
        XCTAssertLessThanOrEqual(duration, 10.15)
    }

    func testReceivedClipStoreExcludesBackupAndIsolatesAccounts() async throws {
        let videoURL = try await makeSyntheticVideo(durationSeconds: 1.5, width: 360, height: 640, frameCount: 6)
        defer { try? FileManager.default.removeItem(at: videoURL) }
        let mp4Data = try Data(contentsOf: videoURL)

        let root = FileManager.default.temporaryDirectory.appending(path: "FoLog-ReceivedTest-\(UUID().uuidString)", directoryHint: .isDirectory)
        defer { try? FileManager.default.removeItem(at: root) }

        let store = ReceivedClipStore(baseDirectory: root)
        let alice = UUID()
        let bob = UUID()
        let share = IncomingVideoShare(
            id: UUID(),
            sender_id: alice,
            sender_display_name: "Alice",
            sender_avatar: 1,
            recipient_key_id: UUID(),
            ephemeral_public_key: "B" + String(repeating: "e", count: 86),
            crypto_version: 1,
            ciphertext_bytes: mp4Data.count,
            duration_ms: 1_500,
            subject: "math",
            committed_at: .now,
            expires_at: .now.addingTimeInterval(3600)
        )
        let meta = VideoShareEncryptedMetadata.sanitized(caption: "Math review", subject: "math", recordedAt: .now, durationMs: 1_500)
        let saved = try await store.save(share: share, metadata: meta, mp4Data: mp4Data, account: bob)

        let accountDir = root.appending(path: bob.uuidString.lowercased(), directoryHint: .isDirectory)
        let excluded = try accountDir.resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup
        XCTAssertEqual(excluded, true)
        XCTAssertNotNil(store.videoURL(for: saved, account: bob))
        XCTAssertNotNil(store.thumbnailURL(for: saved, account: bob))
        XCTAssertTrue(store.list(for: alice).isEmpty)

        try store.delete(shareID: saved.id, for: bob)
        XCTAssertTrue(store.list(for: bob).isEmpty)

        _ = try await store.save(share: share, metadata: meta, mp4Data: mp4Data, account: bob)
        try store.deleteAll(for: bob)
        try store.deleteAll(for: bob)
        XCTAssertFalse(FileManager.default.fileExists(atPath: accountDir.path))
    }

    @MainActor func testFullEncryptedRoundTripAndSignedURLHeaderIsolation() async throws {
        let sampleVideo = try await makeSyntheticVideo(durationSeconds: 1.2, width: 360, height: 640, frameCount: 5)
        defer { try? FileManager.default.removeItem(at: sampleVideo) }

        let root = FileManager.default.temporaryDirectory.appending(path: "FoLog-ServiceTest-\(UUID().uuidString)", directoryHint: .isDirectory)
        defer { try? FileManager.default.removeItem(at: root) }

        let alice = UUID()
        let bob = UUID()
        let keyStore = InMemoryVideoShareKeyStore()
        let clipStore = ReceivedClipStore(baseDirectory: root)
        let compressor = try StubVideoShareCompressor(fileURL: sampleVideo, durationMs: 1_200)
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601

        var registeredKeys: [UUID: VideoSharePublicKey] = [:]
        var blobs: [String: Data] = [:]
        var records: [UUID: IncomingVideoShare] = [:]
        var storagePaths: [UUID: String] = [:]
        var confirmCalls: [UUID] = []
        var cancelCalls: [UUID] = []
        var signedPutSawAuth = false
        var signedGetSawAuth = false

        let transport: (URLRequest) async throws -> (Data, URLResponse) = { req in
            let url = try XCTUnwrap(req.url)
            func respond(_ status: Int, _ body: Data) -> (Data, URLResponse) {
                (body, HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: nil)!)
            }

            if req.httpMethod == "PUT", url.path.contains("/storage/v1/object/upload/sign/") {
                signedPutSawAuth = req.value(forHTTPHeaderField: "Authorization") != nil
                let key = url.lastPathComponent
                blobs[key] = req.httpBody ?? Data()
                return respond(200, Data("{}".utf8))
            }
            if req.httpMethod == "GET", url.path.contains("/storage/v1/object/sign/") {
                signedGetSawAuth = req.value(forHTTPHeaderField: "Authorization") != nil
                let key = url.lastPathComponent
                guard let data = blobs[key] else { return respond(404, Data()) }
                return respond(200, data)
            }

            let body = (try? JSONSerialization.jsonObject(with: req.httpBody ?? Data())) as? [String: Any] ?? [:]
            switch url.path {
            case "/rest/v1/rpc/supports_video_shares":
                return respond(200, Data("true".utf8))
            case "/rest/v1/rpc/upsert_video_share_key":
                let auth = req.value(forHTTPHeaderField: "Authorization") ?? ""
                let owner = auth.contains(bob.uuidString.lowercased()) ? bob : alice
                let keyID = try XCTUnwrap(UUID(uuidString: try XCTUnwrap(body["p_key_id"] as? String)))
                let pubKey = try XCTUnwrap(body["p_public_key"] as? String)
                registeredKeys[owner] = VideoSharePublicKey(user_id: owner, key_id: keyID, public_key: pubKey, algorithm: VideoShareLimits.keyAlgorithm, updated_at: .now)
                return respond(200, Data("null".utf8))
            case "/rest/v1/rpc/friend_video_share_key":
                let target = try XCTUnwrap(UUID(uuidString: try XCTUnwrap(body["target_friend"] as? String)))
                let arr = registeredKeys[target].map { [$0] } ?? []
                return respond(200, try encoder.encode(arr))
            case "/rest/v1/rpc/incoming_video_shares":
                let items = records.values.filter { !confirmCalls.contains($0.id) }
                return respond(200, try encoder.encode(Array(items)))
            case "/rest/v1/rpc/outgoing_video_shares":
                return respond(200, Data("[]".utf8))
            case "/functions/v1/video-shares":
                let action = body["action"] as? String ?? ""
                switch action {
                case "create":
                    let shareID = try XCTUnwrap(UUID(uuidString: try XCTUnwrap(body["share_id"] as? String)))
                    let recipientKeyID = try XCTUnwrap(UUID(uuidString: try XCTUnwrap(body["recipient_key_id"] as? String)))
                    let eph = try XCTUnwrap(body["ephemeral_public_key"] as? String)
                    let bytes = try XCTUnwrap(body["ciphertext_bytes"] as? Int)
                    let duration = try XCTUnwrap(body["duration_ms"] as? Int)
                    let subject = try XCTUnwrap(body["subject"] as? String)
                    let path = "\(shareID.uuidString.lowercased()).bin"
                    storagePaths[shareID] = path
                    records[shareID] = IncomingVideoShare(
                        id: shareID,
                        sender_id: alice,
                        sender_display_name: "Alice",
                        sender_avatar: 0,
                        recipient_key_id: recipientKeyID,
                        ephemeral_public_key: eph,
                        crypto_version: 1,
                        ciphertext_bytes: bytes,
                        duration_ms: duration,
                        subject: subject,
                        committed_at: .now,
                        expires_at: .now.addingTimeInterval(86_400)
                    )
                    let payload: [String: Any] = [
                        "ok": true,
                        "share_id": shareID.uuidString.lowercased(),
                        "upload_url": "https://example.supabase.co/storage/v1/object/upload/sign/video-shares/\(path)?token=tok",
                        "expires_at": ISO8601DateFormatter().string(from: .now.addingTimeInterval(86_400))
                    ]
                    return respond(200, try JSONSerialization.data(withJSONObject: payload))
                case "commit":
                    let shareID = try XCTUnwrap(UUID(uuidString: try XCTUnwrap(body["share_id"] as? String)))
                    let payload: [String: Any] = [
                        "ok": true,
                        "share_id": shareID.uuidString.lowercased(),
                        "recipient_id": bob.uuidString.lowercased(),
                        "committed_at": ISO8601DateFormatter().string(from: .now),
                        "expires_at": ISO8601DateFormatter().string(from: .now.addingTimeInterval(86_400))
                    ]
                    return respond(200, try JSONSerialization.data(withJSONObject: payload))
                case "download":
                    let shareID = try XCTUnwrap(UUID(uuidString: try XCTUnwrap(body["share_id"] as? String)))
                    let item = try XCTUnwrap(records[shareID])
                    let path = try XCTUnwrap(storagePaths[shareID])
                    let payload: [String: Any] = [
                        "ok": true,
                        "download_url": "https://example.supabase.co/storage/v1/object/sign/video-shares/\(path)?token=dl",
                        "share": [
                            "id": item.id.uuidString.lowercased(),
                            "sender_id": item.sender_id.uuidString.lowercased(),
                            "recipient_key_id": item.recipient_key_id.uuidString.lowercased(),
                            "ephemeral_public_key": item.ephemeral_public_key,
                            "ciphertext_bytes": item.ciphertext_bytes
                        ]
                    ]
                    return respond(200, try JSONSerialization.data(withJSONObject: payload))
                case "confirm_received":
                    let shareID = try XCTUnwrap(UUID(uuidString: try XCTUnwrap(body["share_id"] as? String)))
                    confirmCalls.append(shareID)
                    if let path = storagePaths[shareID] { blobs.removeValue(forKey: path) }
                    return respond(200, Data(#"{"ok":true}"#.utf8))
                case "cancel":
                    let shareID = try XCTUnwrap(UUID(uuidString: try XCTUnwrap(body["share_id"] as? String)))
                    cancelCalls.append(shareID)
                    return respond(200, Data(#"{"ok":true}"#.utf8))
                default:
                    return respond(400, Data())
                }
            default:
                return respond(404, Data())
            }
        }

        let bobSession = MockVideoShareSession(userID: bob)
        let bobService = VideoShareService(session: bobSession, keyStore: keyStore, clipStore: clipStore, compressor: compressor, transport: transport)
        let supported = await bobService.checkSupport()
        XCTAssertTrue(supported)
        _ = try await bobService.ensureLocalKeyRegistered()

        let aliceSession = MockVideoShareSession(userID: alice)
        let aliceService = VideoShareService(session: aliceSession, keyStore: keyStore, clipStore: clipStore, compressor: compressor, transport: transport)
        let sent = try await aliceService.sendVideo(fileURL: sampleVideo, to: bob, subject: .math, caption: "Done for today")
        XCTAssertEqual(sent.status, "available")
        XCTAssertFalse(signedPutSawAuth, "Signed upload URL must not carry Authorization header")

        try await bobService.refresh()
        let incoming = try XCTUnwrap(bobService.incomingShares.first)
        let received = try await bobService.receive(incoming)
        XCTAssertEqual(received.caption, "Done for today")
        XCTAssertFalse(signedGetSawAuth, "Signed download URL must not carry Authorization header")
        XCTAssertEqual(confirmCalls, [sent.id])
        XCTAssertTrue(blobs.isEmpty, "Cloud ciphertext must be deleted after confirmation")
        XCTAssertTrue(bobService.incomingShares.isEmpty)

        // Verify refresh() re-confirms already-saved clips without re-downloading.
        confirmCalls.removeAll()
        try await bobService.refresh()
        XCTAssertEqual(confirmCalls, [sent.id])
        XCTAssertTrue(bobService.incomingShares.isEmpty)

        // Key mismatch on an unsaved share must refuse before downloading or confirming.
        confirmCalls.removeAll()
        let mismatchedIncoming = IncomingVideoShare(
            id: UUID(),
            sender_id: incoming.sender_id,
            sender_display_name: incoming.sender_display_name,
            sender_avatar: incoming.sender_avatar,
            recipient_key_id: UUID(),
            ephemeral_public_key: incoming.ephemeral_public_key,
            crypto_version: incoming.crypto_version,
            ciphertext_bytes: incoming.ciphertext_bytes,
            duration_ms: incoming.duration_ms,
            subject: incoming.subject,
            committed_at: incoming.committed_at,
            expires_at: incoming.expires_at
        )
        do {
            _ = try await bobService.receive(mismatchedIncoming)
            XCTFail("Expected keyMismatch")
        } catch let err as VideoShareError {
            XCTAssertEqual(err, .keyMismatch)
        }
        XCTAssertTrue(confirmCalls.isEmpty)

        // LOCAL_ONLY / unavailable session must refuse without hitting transport.
        var hitTransport = false
        let offlineService = VideoShareService(
            session: MockVideoShareSession(available: false, userID: alice),
            keyStore: keyStore,
            clipStore: clipStore,
            compressor: compressor
        ) { _ in
            hitTransport = true
            throw URLError(.badURL)
        }
        let offlineSupport = await offlineService.checkSupport()
        XCTAssertFalse(offlineSupport)
        do {
            _ = try await offlineService.ensureLocalKeyRegistered()
            XCTFail("Expected unavailable")
        } catch let err as VideoShareError {
            XCTAssertEqual(err, .unavailable)
        }
        XCTAssertFalse(hitTransport)

        // Confirm SocialService conforms to VideoShareSessionProviding cleanly.
        let social = SocialService(config: nil)
        let _: any VideoShareSessionProviding = social
    }

    @MainActor func testSendFailureCancelsPendingSlot() async throws {
        let sampleVideo = try await makeSyntheticVideo(durationSeconds: 1.0, width: 360, height: 640, frameCount: 4)
        defer { try? FileManager.default.removeItem(at: sampleVideo) }

        let alice = UUID()
        let bob = UUID()
        let bobKey = StoredVideoShareKey()
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        var cancelledIDs: [String] = []

        let service = VideoShareService(
            session: MockVideoShareSession(userID: alice),
            keyStore: InMemoryVideoShareKeyStore(),
            clipStore: ReceivedClipStore(baseDirectory: FileManager.default.temporaryDirectory.appending(path: "FoLog-Cancel-\(UUID().uuidString)")),
            compressor: try StubVideoShareCompressor(fileURL: sampleVideo)
        ) { req in
            let url = try XCTUnwrap(req.url)
            func respond(_ status: Int, _ body: Data) -> (Data, URLResponse) {
                (body, HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: nil)!)
            }
            if req.httpMethod == "PUT" {
                return respond(500, Data())
            }
            let body = (try? JSONSerialization.jsonObject(with: req.httpBody ?? Data())) as? [String: Any] ?? [:]
            if url.path == "/rest/v1/rpc/friend_video_share_key" {
                let key = VideoSharePublicKey(user_id: bob, key_id: bobKey.keyID, public_key: bobKey.publicKeyBase64URL, algorithm: VideoShareLimits.keyAlgorithm, updated_at: .now)
                return respond(200, try encoder.encode([key]))
            }
            if body["action"] as? String == "create" {
                let id = body["share_id"] as? String ?? ""
                return respond(200, Data("""
                {"ok":true,"share_id":"\(id)","upload_url":"https://example.supabase.co/storage/v1/object/upload/sign/video-shares/x.bin?token=t","expires_at":"2026-12-24T13:15:00Z"}
                """.utf8))
            }
            if body["action"] as? String == "cancel" {
                cancelledIDs.append(body["share_id"] as? String ?? "")
                return respond(200, Data(#"{"ok":true}"#.utf8))
            }
            return respond(404, Data())
        }

        do {
            _ = try await service.sendVideo(fileURL: sampleVideo, to: bob, subject: .study)
            XCTFail("Expected upload failure")
        } catch let err as VideoShareError {
            XCTAssertEqual(err, .failed(500))
        }
        XCTAssertEqual(cancelledIDs.count, 1)
    }

    @MainActor func testOfflineLaunchHydratesSavedReceivedClipsWithoutBackend() async throws {
        let sampleVideo = try await makeSyntheticVideo(durationSeconds: 1.0, width: 360, height: 640, frameCount: 4)
        defer { try? FileManager.default.removeItem(at: sampleVideo) }
        let mp4Data = try Data(contentsOf: sampleVideo)

        let root = FileManager.default.temporaryDirectory.appending(path: "FoLog-OfflineHydrate-\(UUID().uuidString)", directoryHint: .isDirectory)
        defer { try? FileManager.default.removeItem(at: root) }

        let account = UUID()
        let store = ReceivedClipStore(baseDirectory: root)
        let share = IncomingVideoShare(
            id: UUID(),
            sender_id: UUID(),
            sender_display_name: "Alice",
            sender_avatar: 0,
            recipient_key_id: UUID(),
            ephemeral_public_key: "B" + String(repeating: "e", count: 86),
            crypto_version: 1,
            ciphertext_bytes: mp4Data.count,
            duration_ms: 1_000,
            subject: "english",
            committed_at: .now,
            expires_at: .now.addingTimeInterval(3600)
        )
        let meta = VideoShareEncryptedMetadata.sanitized(caption: "Saved clip", subject: "english", recordedAt: .now, durationMs: 1_000)
        let saved = try await store.save(share: share, metadata: meta, mp4Data: mp4Data, account: account)

        // Relaunch while backend requests fail (offline outage).
        let offlineService = VideoShareService(
            session: MockVideoShareSession(available: true, userID: account),
            keyStore: InMemoryVideoShareKeyStore(),
            clipStore: store
        ) { _ in throw URLError(.notConnectedToInternet) }

        XCTAssertEqual(offlineService.receivedClips.map(\.id), [saved.id])
        let supported = await offlineService.checkSupport()
        XCTAssertFalse(supported)
        XCTAssertEqual(offlineService.receivedClips.map(\.id), [saved.id])
        do {
            try await offlineService.refresh()
            XCTFail("Expected offline refresh error")
        } catch {}
        XCTAssertEqual(offlineService.receivedClips.map(\.id), [saved.id])

        // Even when backend availability is disabled (LOCAL_ONLY), saved clips remain accessible.
        let localOnlyService = VideoShareService(
            session: MockVideoShareSession(available: false, userID: account),
            keyStore: InMemoryVideoShareKeyStore(),
            clipStore: store
        ) { _ in throw URLError(.badURL) }
        XCTAssertEqual(localOnlyService.receivedClips.map(\.id), [saved.id])
        localOnlyService.loadLocalReceivedClips()
        XCTAssertEqual(localOnlyService.receivedClips.map(\.id), [saved.id])
    }
}
