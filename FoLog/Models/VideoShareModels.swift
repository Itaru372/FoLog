import Foundation

enum VideoShareLimits {
    static let maxDurationSeconds: Double = 10.0
    static let targetVideoBytes: Int = 1_000_000
    static let maxPlaintextBytes: Int = 1_500_000
    static let maxCiphertextBytes: Int = 2_097_152
    static let minCiphertextBytes: Int = 64
    static let maxMetadataBytes: Int = 16_384
    static let maxCaptionCharacters: Int = 140
    static let ttlHours: Int = 24
    static let cryptoVersion: Int = 1
    static let keyAlgorithm = "P256-HKDF-SHA256-AES256GCM"
}

struct VideoSharePublicKey: Codable, Equatable, Sendable {
    let user_id: UUID
    let key_id: UUID
    let public_key: String
    let algorithm: String
    let updated_at: Date?
}

struct IncomingVideoShare: Codable, Identifiable, Equatable, Sendable {
    let id: UUID
    let sender_id: UUID
    let sender_display_name: String
    let sender_avatar: Int
    let recipient_key_id: UUID
    let ephemeral_public_key: String
    let crypto_version: Int
    let ciphertext_bytes: Int
    let duration_ms: Int
    let subject: String
    let committed_at: Date?
    let expires_at: Date
}

struct OutgoingVideoShare: Codable, Identifiable, Equatable, Sendable {
    let id: UUID
    let recipient_id: UUID
    let recipient_display_name: String
    let recipient_avatar: Int
    let ciphertext_bytes: Int
    let duration_ms: Int
    let subject: String
    let status: String
    let created_at: Date
    let committed_at: Date?
    let expires_at: Date
}

struct VideoShareEncryptedMetadata: Codable, Equatable, Sendable {
    let version: Int
    let caption: String
    let subject: String
    let recordedAt: Date
    let durationMs: Int

    static func sanitized(caption: String, subject: String, recordedAt: Date, durationMs: Int) -> Self {
        let trimmed = caption.trimmingCharacters(in: .whitespacesAndNewlines)
        let bounded = String(trimmed.prefix(VideoShareLimits.maxCaptionCharacters))
        let safeSubject = Subject(rawValue: subject)?.sharedRawValue ?? Subject.unknown.rawValue
        return Self(
            version: VideoShareLimits.cryptoVersion,
            caption: bounded,
            subject: safeSubject,
            recordedAt: recordedAt,
            durationMs: max(100, min(11_000, durationMs))
        )
    }
}

struct ReceivedVideoClip: Codable, Identifiable, Equatable, Sendable {
    let id: UUID
    let senderID: UUID
    let senderDisplayName: String
    let senderAvatar: Int
    let subject: String
    let caption: String
    let durationMs: Int
    let recordedAt: Date
    let receivedAt: Date
    let videoFile: String
    let thumbnailFile: String?
}

enum VideoShareError: LocalizedError, Equatable {
    case unavailable
    case recipientKeyMissing
    case keyMismatch
    case videoTooLarge
    case sensitiveContent, safetyCheckFailed
    case compressionFailed
    case encryptionFailed
    case decryptionFailed
    case expired
    case rateLimited
    case invalidResponse
    case notFriends
    case shareUnavailable
    case failed(Int)

    var errorDescription: String? {
        switch self {
        case .unavailable:
            String(localized: "Video sharing isn't available yet.")
        case .recipientKeyMissing:
            String(localized: "Your friend needs to open FoLog once to receive videos.")
        case .keyMismatch:
            String(localized: "This video can't be decrypted with this device's key.")
        case .videoTooLarge:
            String(localized: "Couldn't shrink the video enough to send.")
        case .sensitiveContent:
            String(localized: "This video may contain nudity. Sharing is blocked.")
        case .safetyCheckFailed:
            String(localized: "Couldn't check this video. Try again later.")
        case .compressionFailed:
            String(localized: "Couldn't prepare the video to send.")
        case .encryptionFailed:
            String(localized: "Couldn't encrypt the video.")
        case .decryptionFailed:
            String(localized: "Couldn't decrypt the received video.")
        case .expired:
            String(localized: "This video share has expired.")
        case .rateLimited:
            String(localized: "Video sharing limit reached. Try again later.")
        case .invalidResponse:
            String(localized: "Received an invalid response while sharing the video.")
        case .notFriends:
            String(localized: "You can only share videos with friends.")
        case .shareUnavailable:
            String(localized: "This video is no longer available.")
        case .failed:
            String(localized: "Couldn't connect. Please try again in a moment.")
        }
    }

    static func userMessage(for error: Error) -> String {
        if let known = error as? VideoShareError { return known.localizedDescription }
        if let known = error as? SocialError { return known.localizedDescription }
        if let known = error as? WebAuthenticationError { return known.localizedDescription }
        return VideoShareError.failed(0).localizedDescription
    }
}
