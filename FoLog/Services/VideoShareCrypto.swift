import CryptoKit
import Foundation
import Security

struct StoredVideoShareKey: Codable, Equatable, Sendable {
    let keyID: UUID
    let privateKeyRaw: Data
    let publicKeyBase64URL: String

    init(keyID: UUID = UUID(), privateKey: P256.KeyAgreement.PrivateKey = .init()) {
        self.keyID = keyID
        self.privateKeyRaw = privateKey.rawRepresentation
        self.publicKeyBase64URL = privateKey.publicKey.x963Representation.base64URL
    }

    func makePrivateKey() throws -> P256.KeyAgreement.PrivateKey {
        do {
            return try P256.KeyAgreement.PrivateKey(rawRepresentation: privateKeyRaw)
        } catch {
            throw VideoShareError.keyMismatch
        }
    }
}

protocol VideoShareKeyStore: Sendable {
    func read(for account: UUID) throws -> StoredVideoShareKey?
    func write(_ key: StoredVideoShareKey, for account: UUID) throws
    func delete(for account: UUID) -> Bool
}

struct KeychainVideoShareKeyStore: VideoShareKeyStore {
    private static let service = "jp.folog.video-share-key"

    private func baseQuery(for account: UUID) -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: Self.service,
            kSecAttrAccount as String: account.uuidString.lowercased()
        ]
    }

    func read(for account: UUID) throws -> StoredVideoShareKey? {
        var query = baseQuery(for: account)
        query[kSecReturnData as String] = true
        var value: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &value)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess, let data = value as? Data else {
            throw VideoShareError.keyMismatch
        }
        return try JSONDecoder().decode(StoredVideoShareKey.self, from: data)
    }

    func write(_ key: StoredVideoShareKey, for account: UUID) throws {
        guard delete(for: account) else { throw VideoShareError.encryptionFailed }
        var query = baseQuery(for: account)
        query[kSecValueData as String] = try JSONEncoder().encode(key)
        query[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        guard SecItemAdd(query as CFDictionary, nil) == errSecSuccess else {
            throw VideoShareError.encryptionFailed
        }
    }

    func delete(for account: UUID) -> Bool {
        let status = SecItemDelete(baseQuery(for: account) as CFDictionary)
        return status == errSecSuccess || status == errSecItemNotFound
    }
}

struct EncryptedVideoShareEnvelope: Equatable, Sendable {
    let ephemeralPublicKeyBase64URL: String
    let ciphertext: Data
}

struct DecryptedVideoSharePayload: Equatable, Sendable {
    let metadata: VideoShareEncryptedMetadata
    let mp4Data: Data
}

enum VideoShareCrypto {
    private static let magic = Data("FLVS".utf8)
    private static let envelopeVersion: UInt8 = 1
    private static let hkdfInfoPrefix = Data("FoLog.VideoShare.CEK.v1".utf8)

    static func aad(shareID: UUID, senderID: UUID, recipientID: UUID, recipientKeyID: UUID) -> Data {
        let text = [
            "FoLog.VideoShare.v1",
            shareID.uuidString.lowercased(),
            senderID.uuidString.lowercased(),
            recipientID.uuidString.lowercased(),
            recipientKeyID.uuidString.lowercased()
        ].joined(separator: "|")
        return Data(text.utf8)
    }

    private static func deriveKey(
        privateKey: P256.KeyAgreement.PrivateKey,
        peerPublicKey: P256.KeyAgreement.PublicKey,
        ephemeralPublicKey: P256.KeyAgreement.PublicKey,
        recipientPublicKey: P256.KeyAgreement.PublicKey,
        salt: Data
    ) throws -> SymmetricKey {
        let secret = try privateKey.sharedSecretFromKeyAgreement(with: peerPublicKey)
        var info = hkdfInfoPrefix
        info.append(ephemeralPublicKey.x963Representation)
        info.append(recipientPublicKey.x963Representation)
        return secret.hkdfDerivedSymmetricKey(
            using: SHA256.self,
            salt: salt,
            sharedInfo: info,
            outputByteCount: 32
        )
    }

    static func encrypt(
        mp4Data: Data,
        metadata: VideoShareEncryptedMetadata,
        shareID: UUID,
        senderID: UUID,
        recipientID: UUID,
        recipientKeyID: UUID,
        recipientPublicKeyBase64URL: String
    ) throws -> EncryptedVideoShareEnvelope {
        guard !mp4Data.isEmpty,
              let recipientKeyData = Data(base64URL: recipientPublicKeyBase64URL),
              let recipientPublicKey = try? P256.KeyAgreement.PublicKey(x963Representation: recipientKeyData)
        else {
            throw VideoShareError.encryptionFailed
        }

        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let metadataJSON: Data
        do {
            metadataJSON = try encoder.encode(metadata)
        } catch {
            throw VideoShareError.encryptionFailed
        }
        guard metadataJSON.count <= VideoShareLimits.maxMetadataBytes else {
            throw VideoShareError.encryptionFailed
        }

        var plaintext = Data(capacity: 9 + metadataJSON.count + mp4Data.count)
        plaintext.append(magic)
        plaintext.append(envelopeVersion)
        var metaLength = UInt32(metadataJSON.count).bigEndian
        withUnsafeBytes(of: &metaLength) { plaintext.append(contentsOf: $0) }
        plaintext.append(metadataJSON)
        plaintext.append(mp4Data)

        guard plaintext.count <= VideoShareLimits.maxPlaintextBytes else {
            throw VideoShareError.videoTooLarge
        }

        let ephemeral = P256.KeyAgreement.PrivateKey()
        let salt = aad(
            shareID: shareID,
            senderID: senderID,
            recipientID: recipientID,
            recipientKeyID: recipientKeyID
        )
        do {
            let key = try deriveKey(
                privateKey: ephemeral,
                peerPublicKey: recipientPublicKey,
                ephemeralPublicKey: ephemeral.publicKey,
                recipientPublicKey: recipientPublicKey,
                salt: salt
            )
            let sealed = try AES.GCM.seal(plaintext, using: key, authenticating: salt)
            guard let combined = sealed.combined,
                  combined.count >= VideoShareLimits.minCiphertextBytes,
                  combined.count <= VideoShareLimits.maxCiphertextBytes
            else {
                throw VideoShareError.videoTooLarge
            }
            return EncryptedVideoShareEnvelope(
                ephemeralPublicKeyBase64URL: ephemeral.publicKey.x963Representation.base64URL,
                ciphertext: combined
            )
        } catch let error as VideoShareError {
            throw error
        } catch {
            throw VideoShareError.encryptionFailed
        }
    }

    static func decrypt(
        ciphertext: Data,
        shareID: UUID,
        senderID: UUID,
        recipientID: UUID,
        recipientKey: StoredVideoShareKey,
        ephemeralPublicKeyBase64URL: String
    ) throws -> DecryptedVideoSharePayload {
        guard ciphertext.count >= VideoShareLimits.minCiphertextBytes,
              ciphertext.count <= VideoShareLimits.maxCiphertextBytes,
              let ephemeralData = Data(base64URL: ephemeralPublicKeyBase64URL),
              let ephemeralPublicKey = try? P256.KeyAgreement.PublicKey(x963Representation: ephemeralData)
        else {
            throw VideoShareError.decryptionFailed
        }

        let privateKey = try recipientKey.makePrivateKey()
        let salt = aad(
            shareID: shareID,
            senderID: senderID,
            recipientID: recipientID,
            recipientKeyID: recipientKey.keyID
        )
        let plaintext: Data
        do {
            let key = try deriveKey(
                privateKey: privateKey,
                peerPublicKey: ephemeralPublicKey,
                ephemeralPublicKey: ephemeralPublicKey,
                recipientPublicKey: privateKey.publicKey,
                salt: salt
            )
            let box = try AES.GCM.SealedBox(combined: ciphertext)
            plaintext = try AES.GCM.open(box, using: key, authenticating: salt)
        } catch {
            throw VideoShareError.decryptionFailed
        }

        return try parseEnvelope(plaintext)
    }

    static func parseEnvelope(_ plaintext: Data) throws -> DecryptedVideoSharePayload {
        guard plaintext.count > 9,
              plaintext.prefix(4) == magic,
              plaintext[plaintext.startIndex.advanced(by: 4)] == envelopeVersion
        else {
            throw VideoShareError.decryptionFailed
        }

        let lengthRange = plaintext.startIndex.advanced(by: 5)..<plaintext.startIndex.advanced(by: 9)
        var rawLength: UInt32 = 0
        _ = withUnsafeMutableBytes(of: &rawLength) { plaintext.copyBytes(to: $0, from: lengthRange) }
        let metaLength = Int(UInt32(bigEndian: rawLength))
        guard metaLength > 0, metaLength <= VideoShareLimits.maxMetadataBytes, plaintext.count > 9 + metaLength else {
            throw VideoShareError.decryptionFailed
        }

        let metaStart = plaintext.startIndex.advanced(by: 9)
        let metaEnd = metaStart.advanced(by: metaLength)
        let metaData = plaintext.subdata(in: metaStart..<metaEnd)
        let mp4Data = plaintext.subdata(in: metaEnd..<plaintext.endIndex)
        guard !mp4Data.isEmpty else {
            throw VideoShareError.decryptionFailed
        }

        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom { decoder in
            let text = try decoder.singleValueContainer().decode(String.self)
            guard let date = DateFormatCache.parseISO8601(text) else {
                throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "Invalid date"))
            }
            return date
        }
        do {
            let metadata = try decoder.decode(VideoShareEncryptedMetadata.self, from: metaData)
            guard metadata.version == VideoShareLimits.cryptoVersion else {
                throw VideoShareError.decryptionFailed
            }
            return DecryptedVideoSharePayload(metadata: metadata, mp4Data: mp4Data)
        } catch let error as VideoShareError {
            throw error
        } catch {
            throw VideoShareError.decryptionFailed
        }
    }
}
