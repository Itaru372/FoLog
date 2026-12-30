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
        if LaunchFlags.isDesignPreview || LaunchFlags.isUITesting {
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
        guard let name, !name.isEmpty, name == URL(filePath: name).lastPathComponent else { return nil }
        return directory.appending(path: name)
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
    static let outputWidth = 1080
    static let outputHeight = 1920
    static let outputBitRate = 4_000_000
    static let darkThumbnailThreshold: Double = 12
    private static let darkImprovementMargin: Double = 4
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
    private var thumbnailLuma: Double?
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
            AVVideoWidthKey: Self.outputWidth, AVVideoHeightKey: Self.outputHeight,
            AVVideoCompressionPropertiesKey: [AVVideoAverageBitRateKey: Self.outputBitRate]
        ])
        input.expectsMediaDataInRealTime = true
        adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input,
            sourcePixelBufferAttributes: [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
                kCVPixelBufferWidthKey as String: Self.outputWidth, kCVPixelBufferHeightKey as String: Self.outputHeight,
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
        let width = CGFloat(Self.outputWidth)
        let height = CGFloat(Self.outputHeight)
        let scale = max(width / image.extent.width, height / image.extent.height)
        let scaled = image.transformed(by: .init(scaleX: scale, y: scale))
        let cropped = scaled.transformed(by: .init(translationX: width / 2 - scaled.extent.midX, y: height / 2 - scaled.extent.midY))
        context.render(cropped, to: pixel)
        let elapsed = accumulated + max(0, now - start)
        let pts = CMTime(seconds: elapsed / Self.speed, preferredTimescale: 600)
        guard !lastPresentation.isValid || pts > lastPresentation else { return }
        if adaptor.append(pixel, withPresentationTime: pts) {
            let luma = Self.averageLuma(of: pixel)
            if Self.shouldReplaceThumbnail(currentLuma: thumbnailLuma, candidateLuma: luma),
               let cg = context.createCGImage(CIImage(cvPixelBuffer: pixel), from: CGRect(x: 0, y: 0, width: Self.outputWidth, height: Self.outputHeight)),
               let jpeg = UIImage(cgImage: cg).jpegData(compressionQuality: 0.8),
               (try? jpeg.write(to: ClipFiles.thumbnail(id), options: .atomic)) != nil {
                if thumbnailLuma != nil {
                    ClipDiagnostics.record("writer thumbnail replaced frames=\(frames)")
                }
                thumbnailLuma = luma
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
            ClipDiagnostics.record("writer finished status=\(writer.status.rawValue) error=\(ClipDiagnostics.errorCode(writer.error)) thumbnailLuma=\(thumbnailLuma.map { String(Int($0.rounded())) } ?? "none")")
            if writer.status == .completed {
                completion(.success(.init(video: ClipFiles.video(id).lastPathComponent,
                    thumbnail: ClipFiles.existing(ClipFiles.thumbnail(id).lastPathComponent)?.lastPathComponent,
                    duration: duration)))
            } else { completion(.failure(writer.error ?? ClipError.write)) }
        }
    }

    static func shouldReplaceThumbnail(currentLuma: Double?, candidateLuma: Double?) -> Bool {
        guard let currentLuma else { return true }
        guard currentLuma < darkThumbnailThreshold else { return false }
        guard let candidateLuma else { return false }
        return candidateLuma >= darkThumbnailThreshold || candidateLuma > currentLuma + darkImprovementMargin
    }

    // Fast sampled Rec.601 average luminance (0...255) for a 32BGRA pixel buffer.
    static func averageLuma(of buffer: CVPixelBuffer) -> Double? {
        CVPixelBufferLockBaseAddress(buffer, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(buffer, .readOnly) }
        guard CVPixelBufferGetPixelFormatType(buffer) == kCVPixelFormatType_32BGRA,
              let base = CVPixelBufferGetBaseAddress(buffer) else { return nil }
        let width = CVPixelBufferGetWidth(buffer), height = CVPixelBufferGetHeight(buffer)
        guard width > 0, height > 0 else { return nil }
        let row = CVPixelBufferGetBytesPerRow(buffer)
        let bytes = base.assumingMemoryBound(to: UInt8.self)
        var sum = 0.0
        var count = 0
        for y in stride(from: 0, to: height, by: max(1, height / 16)) {
            for x in stride(from: 0, to: width, by: max(1, width / 16)) {
                let index = y * row + x * 4
                let b = Double(bytes[index])
                let g = Double(bytes[index + 1])
                let r = Double(bytes[index + 2])
                sum += 0.114 * b + 0.587 * g + 0.299 * r
                count += 1
            }
        }
        return count > 0 ? sum / Double(count) : nil
    }

    static func averageLuma(ofImageAt url: URL) -> Double? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: 64
        ]
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
        return averageLuma(of: image)
    }

    static func averageLuma(of image: CGImage) -> Double? {
        let size = 32
        var rgba = [UInt8](repeating: 0, count: size * size * 4)
        guard let context = CGContext(data: &rgba, width: size, height: size, bitsPerComponent: 8,
                                      bytesPerRow: size * 4, space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        context.draw(image, in: CGRect(x: 0, y: 0, width: size, height: size))
        var sum = 0.0
        let count = size * size
        for i in 0..<count {
            let index = i * 4
            sum += 0.299 * Double(rgba[index]) + 0.587 * Double(rgba[index + 1]) + 0.114 * Double(rgba[index + 2])
        }
        return sum / Double(count)
    }
}

// Repairs stored covers once per file revision without writing to the source video.
@MainActor enum SavedThumbnailRepair {
    private static let cacheKey = "savedThumbnailRepair.v1"
    private static var running = false

    private enum ScanResult {
        case unchanged, failed, replacement(Data)
    }

    static func repair(in context: ModelContext, defaults: UserDefaults = .standard) async {
        guard !running else { return }
        running = true
        defer { running = false }
        let descriptor = FetchDescriptor<FocusSession>(predicate: #Predicate {
            $0.endedAt != nil && $0.videoFile != nil && $0.thumbnailFile != nil
        }, sortBy: [SortDescriptor(\.startedAt, order: .reverse)])
        guard let sessions = try? context.fetch(descriptor) else { return }
        var checked = defaults.dictionary(forKey: cacheKey) as? [String: [String]] ?? [:]
        let ids = Set(sessions.map { $0.id.uuidString })
        checked = checked.filter { ids.contains($0.key) }
        defer { defaults.set(checked, forKey: cacheKey) }

        for session in sessions {
            guard !Task.isCancelled else { return }
            guard !session.isDeleted, session.modelContext != nil,
                  session.clipState != "creating", session.clipState != "recording",
                  let video = session.videoURL, let cover = session.thumbnailURL,
                  video != cover, let revision = revision(video: video, cover: cover) else { continue }
            let key = session.id.uuidString
            guard checked[key] != revision else { continue }
            let result = await Task.detached(priority: .utility) { await scan(video: video, cover: cover) }.value
            // A log can be deleted or its clip changed while decoding is in progress.
            guard !Task.isCancelled, !session.isDeleted, session.modelContext != nil,
                  session.videoURL == video, session.thumbnailURL == cover,
                  Self.revision(video: video, cover: cover) == revision else { continue }
            switch result {
            case .unchanged:
                checked[key] = revision
            case .failed:
                // Transient read failures may recover on the next launch.
                continue
            case .replacement(let jpeg):
                let destination = ClipFiles.thumbnail(UUID())
                do {
                    try jpeg.write(to: destination, options: .atomic)
                    session.thumbnailFile = destination.lastPathComponent
                    try context.save()
                    // The old cover remains available until the regular orphan-file cleanup.
                    checked[key] = Self.revision(video: video, cover: destination)
                } catch {
                    session.thumbnailFile = cover.lastPathComponent
                    try? FileManager.default.removeItem(at: destination)
                }
            }
        }
    }

    private static func revision(video: URL, cover: URL) -> [String]? {
        var values: [String] = []
        for url in [video, cover] {
            guard let attributes = try? url.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey]),
                  let size = attributes.fileSize, let date = attributes.contentModificationDate else { return nil }
            values += [url.lastPathComponent, String(size), String(date.timeIntervalSinceReferenceDate)]
        }
        return values
    }

    nonisolated private static func scan(video: URL, cover: URL) async -> ScanResult {
        guard let luma = TimelapseWriter.averageLuma(ofImageAt: cover) else { return .failed }
        let threshold = TimelapseWriter.darkThumbnailThreshold
        guard luma < threshold else { return .unchanged }
        let asset = AVURLAsset(url: video)
        guard let duration = try? await asset.load(.duration).seconds, duration.isFinite, duration > 0 else { return .failed }
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: TimelapseWriter.outputWidth, height: TimelapseWriter.outputHeight)
        generator.requestedTimeToleranceBefore = .zero
        generator.requestedTimeToleranceAfter = .zero
        var best: CGImage?
        var bestLuma = threshold
        // Sample across the whole clip, avoiding the end timestamp, with bounded decoding work.
        for index in 0..<12 {
            let time = CMTime(seconds: duration * Double(index) / 12, preferredTimescale: 600)
            guard let (image, _) = try? await generator.image(at: time),
                  let brightness = TimelapseWriter.averageLuma(of: image) else { return .failed }
            if brightness >= bestLuma {
                best = image
                bestLuma = brightness
            }
        }
        guard let best else { return .unchanged }
        guard let jpeg = UIImage(cgImage: best).jpegData(compressionQuality: 0.8) else { return .failed }
        return .replacement(jpeg)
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
        let destination = ClipFiles.video(UUID())
        try FileManager.default.moveItem(at: temporary, to: destination)
        let asset = AVURLAsset(url: destination)
        let duration = try await asset.load(.duration).seconds
        let tracks = try await asset.loadTracks(withMediaType: .video)
        let expected = segments.reduce(0) { $0 + $1.duration }
        guard duration.isFinite, duration > 0, !tracks.isEmpty,
              abs(duration - expected) <= max(0.15, expected * 0.01) else { throw ClipError.write }
        let chosenThumbnail = preferredThumbnail(in: segments)
        let intermediates = segments.flatMap { segment in
            [segment.video, segment.thumbnail].compactMap { $0 }.filter { $0 != chosenThumbnail }
        }
        ClipDiagnostics.record("segments joined count=\(segments.count)")
        return RecordedClip(video: destination.lastPathComponent, thumbnail: chosenThumbnail,
                            duration: duration, discardAfterSave: intermediates)
    }

    // Prefer the first existing thumbnail that isn't nearly black; fall back to the first available.
    static func preferredThumbnail(in segments: [RecordedClip]) -> String? {
        var fallback: String?
        for segment in segments {
            guard let name = segment.thumbnail, let url = ClipFiles.existing(name) else { continue }
            if fallback == nil { fallback = name }
            if let luma = TimelapseWriter.averageLuma(ofImageAt: url),
               luma >= TimelapseWriter.darkThumbnailThreshold {
                return name
            }
        }
        return fallback
    }
}

enum ClipError: LocalizedError {
    case write, missing, noAudio
    var errorDescription: String? {
        switch self {
        case .write: String(localized: "Couldn't save the video.")
        case .missing: String(localized: "Video not found.")
        case .noAudio: String(localized: "This audio file can't be used. Choose another file.")
        }
    }
    static func userMessage(for error: Error, fallback: String) -> String {
        (error as? ClipError)?.localizedDescription ?? fallback
    }
}

enum ClipExporter {
    // Compose only local media.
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
        let exportPreset = AVAssetExportSession.exportPresets(compatibleWith: composition)
            .contains(AVAssetExportPreset1920x1080) ? AVAssetExportPreset1920x1080 : AVAssetExportPreset1280x720
        guard let exporter = AVAssetExportSession(asset: composition, presetName: exportPreset) else { throw ClipError.write }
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
