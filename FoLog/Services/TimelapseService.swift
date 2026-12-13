import AVFoundation
import ImageIO
import SwiftData
import UIKit

// Debug diagnostics deliberately omit image data, filenames, account details and error descriptions.
enum ClipDiagnostics {
    static func record(_ event: String) {
        #if DEBUG
        NSLog("[FoLogClip] %@", event)
        #endif
    }
    static func errorCode(_ error: Error?) -> String {
        guard let error = error as NSError? else { return "none" }
        return "\(error.domain):\(error.code)"
    }
}

enum ClipFiles {
    static let directory: URL = {
        var root = URL.applicationSupportDirectory
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("--design-preview") || ProcessInfo.processInfo.arguments.contains("--ui-test") {
            root = URL.temporaryDirectory.appending(path: "FoLog-Preview", directoryHint: .isDirectory)
        }
        #endif
        let url = root.appending(path: "Clips", directoryHint: .isDirectory)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }()
    static func existingFileNames(in directory: URL = ClipFiles.directory) -> Set<String> {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: directory.path)) ?? []
        return Set(names)
    }
    static func removeUnreferenced(keeping names: Set<String>, in directory: URL = ClipFiles.directory) {
        let files = (try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)) ?? []
        for file in files where !names.contains(file.lastPathComponent) { try? FileManager.default.removeItem(at: file) }
    }
    @MainActor static func removeLeftovers(in context: ModelContext) {
        #if DEBUG
        let hostingUnitTests = NSClassFromString("XCTestCase") != nil
        #else
        let hostingUnitTests = false
        #endif
        guard !hostingUnitTests, !existingFileNames().isEmpty,
              let sessions = try? context.fetch(FetchDescriptor<FocusSession>()) else { return }
        removeUnreferenced(keeping: Set(sessions.flatMap(\.clipFiles)))
    }
    static func url(_ name: String?) -> URL? {
        guard let name, !name.isEmpty, name != ".", name != "..",
              !name.contains("/"), !name.contains("\0") else { return nil }
        let resolved = directory.appending(path: name)
        guard resolved.standardizedFileURL.deletingLastPathComponent() == directory.standardizedFileURL else { return nil }
        return resolved
    }
    static func existing(_ name: String?) -> URL? {
        guard let url = url(name), FileManager.default.fileExists(atPath: url.path) else { return nil }
        return url
    }
    static func video(_ id: UUID) -> URL { directory.appending(path: "\(id.uuidString).mp4") }
    static func thumbnail(_ id: UUID) -> URL { directory.appending(path: "\(id.uuidString).jpg") }
}

struct RecordedClip {
    let video: String
    let thumbnail: String?
    let duration: Double
    // Only files created as intermediate segments for this recording.
    var discardAfterSave: [String] = []
}

// Only the camera's serial queue touches this writer. Pauses never contribute frames or time.
final class TimelapseWriter {
    static let speed: Double = 150
    static let frameInterval: Double = 5
    private let writer: AVAssetWriter
    private let input: AVAssetWriterInput
    private let adaptor: AVAssetWriterInputPixelBufferAdaptor
    private let context = CIContext(options: [.cacheIntermediates: false])
    private let id: UUID
    private var resumedAt: Double?
    private var accumulated: Double = 0
    private var nextCapture: Double = 0
    private var lastPresentation = CMTime.invalid
    private var frames = 0
    private var callbacks = 0
    private var notReady = 0
    private var noPool = 0
    private var allocationFailures = 0
    private(set) var failure: Error?

    init(id: UUID, assetWriter: AVAssetWriter? = nil) throws {
        self.id = id
        writer = try assetWriter ?? AVAssetWriter(outputURL: ClipFiles.video(id), fileType: .mp4)
        input = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264,
            AVVideoWidthKey: 720, AVVideoHeightKey: 1280,
            AVVideoCompressionPropertiesKey: [AVVideoAverageBitRateKey: 2_000_000]
        ])
        input.expectsMediaDataInRealTime = true
        adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input,
            sourcePixelBufferAttributes: [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
                kCVPixelBufferWidthKey as String: 720, kCVPixelBufferHeightKey as String: 1280,
                kCVPixelBufferIOSurfacePropertiesKey as String: [:]])
        guard writer.canAdd(input) else { throw ClipError.write }
        writer.add(input)
        guard writer.startWriting() else { throw writer.error ?? ClipError.write }
        writer.startSession(atSourceTime: .zero)
        ClipDiagnostics.record("writer started status=\(writer.status.rawValue)")
    }
    func resume(at now: Double = ProcessInfo.processInfo.systemUptime) {
        if resumedAt == nil {
            resumedAt = now; nextCapture = now
            ClipDiagnostics.record("writer resumed status=\(writer.status.rawValue) frames=\(frames)")
        }
    }
    func pause(at now: Double = ProcessInfo.processInfo.systemUptime) {
        if let start = resumedAt {
            accumulated += max(0, now - start); resumedAt = nil
            ClipDiagnostics.record("writer paused status=\(writer.status.rawValue) frames=\(frames)")
        }
    }
    func append(_ source: CVPixelBuffer, orientation: CGImagePropertyOrientation = .up, at now: Double = ProcessInfo.processInfo.systemUptime) {
        callbacks += 1
        if writer.status == .failed { failure = writer.error ?? ClipError.write }
        guard let start = resumedAt, now >= nextCapture, failure == nil, writer.status == .writing else { return }
        guard input.isReadyForMoreMediaData else { notReady += 1; return }
        guard let pool = adaptor.pixelBufferPool else { noPool += 1; return }
        var pixel: CVPixelBuffer?
        guard CVPixelBufferPoolCreatePixelBuffer(nil, pool, &pixel) == kCVReturnSuccess, let pixel else { allocationFailures += 1; return }
        let image = CIImage(cvPixelBuffer: source).oriented(orientation)
        let scale = max(720 / image.extent.width, 1280 / image.extent.height)
        let scaled = image.transformed(by: .init(scaleX: scale, y: scale))
        let cropped = scaled.transformed(by: .init(translationX: 360 - scaled.extent.midX, y: 640 - scaled.extent.midY))
        context.render(cropped, to: pixel)
        let elapsed = accumulated + max(0, now - start)
        let pts = CMTime(seconds: elapsed / Self.speed, preferredTimescale: 600)
        guard !lastPresentation.isValid || pts > lastPresentation else { return }
        if adaptor.append(pixel, withPresentationTime: pts) {
            if frames == 0, let cg = context.createCGImage(cropped, from: CGRect(x: 0, y: 0, width: 720, height: 1280)) {
                try? UIImage(cgImage: cg).jpegData(compressionQuality: 0.8)?.write(to: ClipFiles.thumbnail(id), options: .atomic)
            }
            frames += 1; lastPresentation = pts; nextCapture = now + Self.frameInterval
            if frames == 1 { ClipDiagnostics.record("writer first frame appended") }
        } else {
            failure = writer.error ?? ClipError.write
            ClipDiagnostics.record("writer append failed status=\(writer.status.rawValue) error=\(ClipDiagnostics.errorCode(failure))")
        }
    }
    func finish(at now: Double = ProcessInfo.processInfo.systemUptime, _ completion: @escaping (Result<RecordedClip?, Error>) -> Void) {
        pause(at: now)
        ClipDiagnostics.record("writer finishing status=\(writer.status.rawValue) frames=\(frames) callbacks=\(callbacks) notReady=\(notReady) noPool=\(noPool) allocationFailures=\(allocationFailures) writerError=\(ClipDiagnostics.errorCode(writer.error)) priorError=\(ClipDiagnostics.errorCode(failure))")
        if let failure {
            if writer.status == .writing { writer.cancelWriting() }
            try? FileManager.default.removeItem(at: ClipFiles.video(id))
            try? FileManager.default.removeItem(at: ClipFiles.thumbnail(id))
            completion(.failure(failure)); return
        }
        guard writer.status == .writing else {
            // A writer can fail or be cancelled after its last camera callback.
            // Do not misreport that failure as an ordinary empty recording.
            completion(.failure(writer.error ?? ClipError.write)); return
        }
        guard frames > 0 else {
            writer.cancelWriting()
            try? FileManager.default.removeItem(at: ClipFiles.video(id))
            completion(.success(nil)); return
        }
        let end = CMTimeMaximum(CMTime(seconds: accumulated / Self.speed, preferredTimescale: 600),
                                lastPresentation + CMTime(value: 1, timescale: 30))
        writer.endSession(atSourceTime: end)
        input.markAsFinished()
        let duration = end.seconds
        writer.finishWriting { [self] in
            ClipDiagnostics.record("writer finished status=\(writer.status.rawValue) error=\(ClipDiagnostics.errorCode(writer.error))")
            if writer.status == .completed {
                completion(.success(.init(video: ClipFiles.video(id).lastPathComponent,
                    thumbnail: ClipFiles.existing(ClipFiles.thumbnail(id).lastPathComponent)?.lastPathComponent,
                    duration: duration)))
            } else { completion(.failure(writer.error ?? ClipError.write)) }
        }
    }
}

enum ClipSegmentJoiner {
    static func join(_ segments: [RecordedClip]) async throws -> RecordedClip? {
        guard let first = segments.first else { return nil }
        guard segments.count > 1 else { return first }
        let videos = try segments.map { segment in
            guard let url = ClipFiles.existing(segment.video) else { throw ClipError.missing }
            return url
        }
        let temporary = try await ClipExporter.export(videos: videos)
        do {
            let asset = AVURLAsset(url: temporary)
            let duration = try await asset.load(.duration).seconds
            let tracks = try await asset.loadTracks(withMediaType: .video)
            let expected = segments.reduce(0) { $0 + $1.duration }
            guard duration.isFinite, duration > 0, !tracks.isEmpty,
                  abs(duration - expected) <= max(0.15, expected * 0.01) else { throw ClipError.write }
            let destination = ClipFiles.video(UUID())
            try FileManager.default.moveItem(at: temporary, to: destination)
            let retainedThumbnail = segments.compactMap(\.thumbnail).first
            let intermediates = segments.flatMap { segment in
                [segment.video, segment.thumbnail].compactMap { $0 }.filter { $0 != retainedThumbnail }
            }
            ClipDiagnostics.record("segments joined count=\(segments.count)")
            return RecordedClip(video: destination.lastPathComponent, thumbnail: retainedThumbnail,
                                duration: duration, discardAfterSave: intermediates)
        } catch {
            try? FileManager.default.removeItem(at: temporary)
            throw error
        }
    }
}

enum ClipError: LocalizedError {
    case write, missing, noAudio
    var errorDescription: String? {
        switch self {
        case .write: "動画を保存できませんでした。"
        case .missing: "動画が見つかりません。"
        case .noAudio: "この音源は使えません。別のファイルを選んでください。"
        }
    }
}

enum ClipExporter {
    // Compose only local media. No Apple Music / Spotify stream is captured or exported.
    static func compose(videos: [URL], music: URL? = nil) async throws -> AVMutableComposition {
        guard !videos.isEmpty else { throw ClipError.missing }
        let composition = AVMutableComposition()
        guard let track = composition.addMutableTrack(withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid) else { throw ClipError.write }
        var cursor = CMTime.zero
        for url in videos {
            let asset = AVURLAsset(url: url)
            guard let source = try await asset.loadTracks(withMediaType: .video).first else { throw ClipError.missing }
            let duration = try await asset.load(.duration)
            guard duration.isNumeric && duration > .zero else { throw ClipError.missing }
            try track.insertTimeRange(.init(start: .zero, duration: duration), of: source, at: cursor)
            cursor = cursor + duration
        }
        if let music {
            let asset = AVURLAsset(url: music)
            guard let source = try await asset.loadTracks(withMediaType: .audio).first,
                  let audio = composition.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid) else { throw ClipError.noAudio }
            let duration = try await asset.load(.duration)
            guard duration.isNumeric && duration > .zero else { throw ClipError.noAudio }
            var position = CMTime.zero
            while position < cursor {
                let length = CMTimeMinimum(duration, cursor - position)
                try audio.insertTimeRange(.init(start: .zero, duration: length), of: source, at: position)
                position = position + length
            }
        }
        return composition
    }
    static func export(videos: [URL], music: URL? = nil) async throws -> URL {
        let composition = try await compose(videos: videos, music: music)
        let destination = URL.temporaryDirectory.appending(path: "FoLog-\(UUID().uuidString).mp4")
        if music == nil, let passthrough = AVAssetExportSession(asset: composition, presetName: AVAssetExportPresetPassthrough) {
            do {
                try await passthrough.export(to: destination, as: .mp4)
                return destination
            } catch {
                try? FileManager.default.removeItem(at: destination)
            }
        }
        guard let exporter = AVAssetExportSession(asset: composition, presetName: AVAssetExportPreset1280x720) else { throw ClipError.write }
        do { try await exporter.export(to: destination, as: .mp4) }
        catch { try? FileManager.default.removeItem(at: destination); throw error }
        return destination
    }
    static func importAudio(_ url: URL) async throws -> String {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        let asset = AVURLAsset(url: url)
        guard try await !asset.loadTracks(withMediaType: .audio).isEmpty,
              try await asset.load(.isExportable) else { throw ClipError.noAudio }
        let name = "music-\(UUID().uuidString).\(url.pathExtension.isEmpty ? "m4a" : url.pathExtension)"
        try FileManager.default.copyItem(at: url, to: ClipFiles.directory.appending(path: name))
        return name
    }
}
