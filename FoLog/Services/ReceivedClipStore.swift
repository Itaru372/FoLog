import AVFoundation
import Foundation
import UIKit
import SensitiveContentAnalysis

enum SharedVideoSafety {
    static func check(_ url: URL) async throws {
        let analyzer = SCSensitivityAnalyzer()
        guard analyzer.analysisPolicy != .disabled else { return }
        do {
            let result = try await analyzer.videoAnalysis(forFileAt: url).hasSensitiveContent()
            if result.isSensitive { throw VideoShareError.sensitiveContent }
        } catch let error as VideoShareError {
            throw error
        } catch {
            throw VideoShareError.safetyCheckFailed
        }
    }
}

final class ReceivedClipStore: Sendable {
    private let baseDirectory: URL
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

    init(baseDirectory: URL = URL.applicationSupportDirectory.appending(path: "ReceivedClips", directoryHint: .isDirectory)) {
        self.baseDirectory = baseDirectory
    }

    private func accountDirectory(for account: UUID, create: Bool) throws -> URL {
        let dir = baseDirectory.appending(path: account.uuidString.lowercased(), directoryHint: .isDirectory)
        if create {
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            var values = URLResourceValues()
            values.isExcludedFromBackup = true
            var mutableDir = dir
            try mutableDir.setResourceValues(values)
        }
        return dir
    }

    private func safeFileURL(in directory: URL, fileName: String?) -> URL? {
        guard let fileName, !fileName.isEmpty, fileName == URL(filePath: fileName).lastPathComponent else {
            return nil
        }
        return directory.appending(path: fileName)
    }

    private func indexURL(in directory: URL) -> URL {
        directory.appending(path: "index.json")
    }

    private func readIndex(from directory: URL) -> [ReceivedVideoClip] {
        guard let data = try? Data(contentsOf: indexURL(in: directory)),
              let clips = try? decoder.decode([ReceivedVideoClip].self, from: data)
        else { return [] }
        return clips
    }

    private func writeIndex(_ clips: [ReceivedVideoClip], to directory: URL) throws {
        let data = try encoder.encode(clips)
        try data.write(to: indexURL(in: directory), options: .atomic)
    }

    func save(
        share: IncomingVideoShare,
        metadata: VideoShareEncryptedMetadata,
        mp4Data: Data,
        account: UUID,
        receivedAt: Date = .now
    ) async throws -> ReceivedVideoClip {
        let dir = try accountDirectory(for: account, create: true)
        let videoName = "\(share.id.uuidString.lowercased()).mp4"
        let thumbName = "\(share.id.uuidString.lowercased()).jpg"
        let videoURL = dir.appending(path: videoName)
        let thumbURL = dir.appending(path: thumbName)

        do {
            try mp4Data.write(to: videoURL, options: .atomic)
        } catch {
            throw VideoShareError.decryptionFailed
        }

        do {
            try await SharedVideoSafety.check(videoURL)
        } catch {
            try removeIfPresent(videoURL)
            throw error
        }
        let asset = AVURLAsset(url: videoURL)
        let videoTracks = (try? await asset.loadTracks(withMediaType: .video)) ?? []
        let duration = (try? await asset.load(.duration).seconds) ?? 0
        guard !videoTracks.isEmpty, duration.isFinite, duration > 0 else {
            try removeIfPresent(videoURL)
            throw VideoShareError.decryptionFailed
        }

        var savedThumbnail: String?
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: 540, height: 960)
        if let (cgImage, _) = try? await generator.image(at: .zero),
           let jpeg = UIImage(cgImage: cgImage).jpegData(compressionQuality: 0.78),
           (try? jpeg.write(to: thumbURL, options: .atomic)) != nil {
            savedThumbnail = thumbName
        }

        let clip = ReceivedVideoClip(
            id: share.id,
            senderID: share.sender_id,
            senderDisplayName: share.sender_display_name,
            senderAvatar: share.sender_avatar,
            subject: metadata.subject,
            caption: metadata.caption,
            durationMs: metadata.durationMs,
            recordedAt: metadata.recordedAt,
            receivedAt: receivedAt,
            videoFile: videoName,
            thumbnailFile: savedThumbnail
        )
        var clips = readIndex(from: dir).filter { $0.id != clip.id }
        clips.insert(clip, at: 0)
        clips.sort { $0.receivedAt > $1.receivedAt }
        try writeIndex(clips, to: dir)
        return clip
    }

    func list(for account: UUID) -> [ReceivedVideoClip] {
        guard let dir = try? accountDirectory(for: account, create: false) else { return [] }
        return readIndex(from: dir).sorted { $0.receivedAt > $1.receivedAt }
    }

    func clip(shareID: UUID, for account: UUID) -> ReceivedVideoClip? {
        list(for: account).first { $0.id == shareID }
    }

    func videoURL(for clip: ReceivedVideoClip, account: UUID) -> URL? {
        guard let dir = try? accountDirectory(for: account, create: false),
              let url = safeFileURL(in: dir, fileName: clip.videoFile),
              FileManager.default.fileExists(atPath: url.path)
        else { return nil }
        return url
    }

    func thumbnailURL(for clip: ReceivedVideoClip, account: UUID) -> URL? {
        guard let dir = try? accountDirectory(for: account, create: false),
              let url = safeFileURL(in: dir, fileName: clip.thumbnailFile),
              FileManager.default.fileExists(atPath: url.path)
        else { return nil }
        return url
    }

    private func removeIfPresent(_ url: URL) throws {
        do { try FileManager.default.removeItem(at: url) }
        catch CocoaError.fileNoSuchFile { return }
    }

    func delete(shareID: UUID, for account: UUID) throws {
        let dir = try accountDirectory(for: account, create: false)
        let existing = try decoder.decode([ReceivedVideoClip].self, from: Data(contentsOf: indexURL(in: dir)))
        guard existing.contains(where: { $0.id == shareID }) else { return }
        let stem = shareID.uuidString.lowercased()
        try removeIfPresent(dir.appending(path: stem + ".mp4"))
        try removeIfPresent(dir.appending(path: stem + ".jpg"))
        try writeIndex(existing.filter { $0.id != shareID }, to: dir)
    }

    func deleteAll(for account: UUID) throws {
        try removeIfPresent(accountDirectory(for: account, create: false))
    }
}
