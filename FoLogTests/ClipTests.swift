import XCTest
import AVFoundation
import CoreImage
import SwiftData
import UIKit
@testable import FoLog

final class ClipTests: XCTestCase {
    private func pixel() throws -> CVPixelBuffer {
        var buffer: CVPixelBuffer?
        let result = CVPixelBufferCreate(nil, 720, 1280, kCVPixelFormatType_32BGRA,
            [kCVPixelBufferIOSurfacePropertiesKey as String: [:]] as CFDictionary, &buffer)
        XCTAssertEqual(result, kCVReturnSuccess)
        let pixel = try XCTUnwrap(buffer)
        CIContext().render(CIImage(color: .init(red: 0.2, green: 0.3, blue: 0.9)).cropped(to: .init(x: 0, y: 0, width: 720, height: 1280)), to: pixel)
        return pixel
    }
    private func clip(_ id: UUID) async throws -> RecordedClip {
        let writer = try TimelapseWriter(id: id)
        let buffer = try pixel()
        writer.resume(at: 100)
        for index in 0..<4 {
            writer.append(buffer, at: 100 + Double(index * 5))
            try await Task.sleep(for: .milliseconds(30))
        }
        let clip: RecordedClip? = try await withCheckedThrowingContinuation { continuation in
            writer.finish(at: 120) { continuation.resume(with: $0) }
        }
        return try XCTUnwrap(clip)
    }
    private func remove(_ id: UUID) {
        try? FileManager.default.removeItem(at: ClipFiles.video(id))
        try? FileManager.default.removeItem(at: ClipFiles.thumbnail(id))
    }
    private func brightnessRange(_ buffer: CVPixelBuffer) -> (Int, Int)? {
        CVPixelBufferLockBaseAddress(buffer, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(buffer, .readOnly) }
        guard CVPixelBufferGetPixelFormatType(buffer) == kCVPixelFormatType_32BGRA,
              let base = CVPixelBufferGetBaseAddress(buffer) else { return nil }
        let width = CVPixelBufferGetWidth(buffer), height = CVPixelBufferGetHeight(buffer)
        let row = CVPixelBufferGetBytesPerRow(buffer)
        let bytes = base.assumingMemoryBound(to: UInt8.self)
        var low = 255, high = 0
        for y in stride(from: 0, to: height, by: max(1, height / 16)) {
            for x in stride(from: 0, to: width, by: max(1, width / 16)) {
                let index = y * row + x * 4
                let value = (Int(bytes[index]) + Int(bytes[index + 1]) + Int(bytes[index + 2])) / 3
                low = min(low, value); high = max(high, value)
            }
        }
        return (low, high)
    }
    func testTimelapseOmitsAudioAndLongPause() async throws {
        let id = UUID(); defer { remove(id) }
        let writer = try TimelapseWriter(id: id)
        let buffer = try pixel()
        writer.resume(at: 100)
        writer.append(buffer, at: 100)
        try await Task.sleep(for: .milliseconds(30))
        writer.append(buffer, at: 105)
        writer.pause(at: 110)
        writer.append(buffer, at: 300) // Must not encode a frame while paused.
        writer.resume(at: 1000)
        try await Task.sleep(for: .milliseconds(30))
        writer.append(buffer, at: 1000)
        let result: RecordedClip? = try await withCheckedThrowingContinuation { continuation in
            writer.finish(at: 1005) { continuation.resume(with: $0) }
        }
        let output = try XCTUnwrap(result)
        let url = try XCTUnwrap(ClipFiles.existing(output.video))
        let asset = AVURLAsset(url: url)
        let duration = try await asset.load(.duration).seconds
        let audio = try await asset.loadTracks(withMediaType: .audio)
        XCTAssertTrue(audio.isEmpty)
        XCTAssertEqual(duration, 15 / 150, accuracy: 0.04)
        XCTAssertNotNil(ClipFiles.existing(output.thumbnail))
        let tracks = try await asset.loadTracks(withMediaType: .video)
        let track = try XCTUnwrap(tracks.first)
        let reader = try AVAssetReader(asset: asset)
        let frames = AVAssetReaderTrackOutput(track: track, outputSettings: nil)
        reader.add(frames); XCTAssertTrue(reader.startReading())
        var count = 0
        while let sample = frames.copyNextSampleBuffer() {
            let pts = CMSampleBufferGetPresentationTimeStamp(sample)
            // H.264 also emits codec/configuration buffers without a presentation time.
            guard pts.isNumeric else { continue }
            count += 1
            XCTAssertLessThanOrEqual(pts.seconds, duration + 0.001)
        }
        // Coded buffers are not a one-to-one frame count; require playable, bounded media.
        XCTAssertGreaterThan(count, 0)
    }
    func testEmptyRecordingDoesNotFabricateClip() async throws {
        let id = UUID(); defer { remove(id) }
        let writer = try TimelapseWriter(id: id)
        let result: RecordedClip? = try await withCheckedThrowingContinuation { continuation in
            writer.finish { continuation.resume(with: $0) }
        }
        XCTAssertNil(result)
        XCTAssertNil(ClipFiles.existing(ClipFiles.video(id).lastPathComponent))
    }

    func testTimelapseRotatesSampledFramesBeforeCropping() async throws {
        let id = UUID(); defer { remove(id) }
        let writer = try TimelapseWriter(id: id)
        let source = try pixel()
        let context = CIContext()
        let canvas = CGRect(x: 0, y: 0, width: 720, height: 1280)
        let whiteSide = CIImage(color: .white).cropped(to: .init(x: 360, y: 0, width: 360, height: 1280))
        context.render(whiteSide.composited(over: CIImage(color: .black).cropped(to: canvas)), to: source)
        writer.resume(at: 100)
        writer.append(source, orientation: CameraRotation(nearestTo: 90).imageOrientation, at: 100)
        let result: RecordedClip? = try await withCheckedThrowingContinuation { continuation in
            writer.finish(at: 105) { continuation.resume(with: $0) }
        }
        let clip = try XCTUnwrap(result)
        let url = try XCTUnwrap(ClipFiles.existing(clip.video))
        let generator = AVAssetImageGenerator(asset: AVURLAsset(url: url))
        let (frame, _) = try await generator.image(at: .zero)
        let image = CIImage(cgImage: frame)
        func brightness(_ x: CGFloat, _ y: CGFloat) -> UInt8 {
            var value: [UInt8] = [0, 0, 0, 0]
            context.render(image, toBitmap: &value, rowBytes: 4, bounds: .init(x: x, y: y, width: 1, height: 1),
                           format: .RGBA8, colorSpace: CGColorSpaceCreateDeviceRGB())
            return value[0]
        }
        XCTAssertLessThan(brightness(270, 1440), 25)
        XCTAssertLessThan(brightness(810, 1440), 25)
        XCTAssertGreaterThan(brightness(270, 480), 230)
        XCTAssertGreaterThan(brightness(810, 480), 230)
    }

    func testInterruptedWriterReportsFailureInsteadOfEmptyRecording() async throws {
        let id = UUID(); defer { remove(id) }
        let assetWriter = try AVAssetWriter(outputURL: ClipFiles.video(id), fileType: .mp4)
        let writer = try TimelapseWriter(id: id, assetWriter: assetWriter)
        assetWriter.cancelWriting()
        do {
            let _: RecordedClip? = try await withCheckedThrowingContinuation { continuation in
                writer.finish { continuation.resume(with: $0) }
            }
            XCTFail("An interrupted writer must be reported as a failure")
        } catch {
            XCTAssertEqual(assetWriter.status, .cancelled)
        }
    }

    func testSegmentJoinPreservesSourcesUntilTheResultIsSaved() async throws {
        let firstID = UUID(), secondID = UUID()
        var joinedURL: URL?
        defer {
            remove(firstID); remove(secondID)
            if let joinedURL { try? FileManager.default.removeItem(at: joinedURL) }
        }
        let first = try await clip(firstID), second = try await clip(secondID)
        let result = try await ClipSegmentJoiner.join([first, second])
        let joined = try XCTUnwrap(result)
        joinedURL = try XCTUnwrap(ClipFiles.existing(joined.video))
        XCTAssertNotEqual(joined.video, first.video)
        XCTAssertNotEqual(joined.video, second.video)
        XCTAssertNotNil(ClipFiles.existing(first.video))
        XCTAssertNotNil(ClipFiles.existing(second.video))
        XCTAssertEqual(joined.thumbnail, first.thumbnail)
        XCTAssertEqual(Set(joined.discardAfterSave), Set([first.video, second.video, second.thumbnail].compactMap { $0 }))
        XCTAssertEqual(joined.duration, first.duration + second.duration, accuracy: 0.15)
        let tracks = try await AVURLAsset(url: try XCTUnwrap(joinedURL)).loadTracks(withMediaType: .video)
        XCTAssertFalse(tracks.isEmpty)

        let missing = RecordedClip(video: "\(UUID().uuidString).mp4", thumbnail: nil, duration: 1)
        do {
            _ = try await ClipSegmentJoiner.join([first, missing])
            XCTFail("A missing segment must fail without deleting completed segments")
        } catch ClipError.missing {
            XCTAssertNotNil(ClipFiles.existing(first.video))
        }
    }

    func testLeftoverSweepKeepsOnlyFilesASessionStillUses() throws {
        let folder = URL.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        for name in ["kept.mp4", "kept.jpg", "music-kept.m4a", "segment.mp4", "segment.jpg", "music-unused.m4a"] {
            try Data([1]).write(to: folder.appending(path: name))
        }
        let session = FocusSession(targetMinutes: 25)
        session.videoFile = "kept.mp4"; session.thumbnailFile = "kept.jpg"; session.dayMusicFile = "music-kept.m4a"
        ClipFiles.removeUnreferenced(keeping: Set(session.clipFiles), in: folder)
        XCTAssertEqual(Set(try FileManager.default.contentsOfDirectory(atPath: folder.path)), ["kept.mp4", "kept.jpg", "music-kept.m4a"])
    }

    @MainActor private func verifyPhysicalCameraRecording(pauseAndResume: Bool) async throws {
        #if targetEnvironment(simulator)
        throw XCTSkip("A physical camera is required")
        #else
        let previousIdleTimerSetting = UIApplication.shared.isIdleTimerDisabled
        UIApplication.shared.isIdleTimerDisabled = true
        defer { UIApplication.shared.isIdleTimerDisabled = previousIdleTimerSetting }
        let id = UUID(); defer { remove(id) }
        let camera = CameraService()
        try await camera.beginRecording(id: id)
        let started = await camera.start()
        XCTAssertTrue(started, "The physical camera could not start")
        guard started else { _ = try? await camera.finishRecording(); return }
        try await Task.sleep(for: .seconds(8))
        if pauseAndResume {
            camera.stop()
            try await Task.sleep(for: .seconds(2))
            let resumed = await camera.start()
            XCTAssertTrue(resumed, "The physical camera could not resume")
            try await Task.sleep(for: .seconds(8))
        }
        camera.stop()
        let result = try await camera.finishRecording()
        let clip = try XCTUnwrap(result, "The physical camera did not produce a clip")
        let url = try XCTUnwrap(ClipFiles.existing(clip.video))
        let asset = AVURLAsset(url: url)
        let duration = try await asset.load(.duration).seconds
        let videoTracks = try await asset.loadTracks(withMediaType: .video)
        XCTAssertGreaterThan(duration, 0)
        XCTAssertFalse(videoTracks.isEmpty)
        if let track = videoTracks.first {
            let reader = try AVAssetReader(asset: asset)
            let frames = AVAssetReaderTrackOutput(track: track, outputSettings: [
                kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA
            ])
            reader.add(frames)
            XCTAssertTrue(reader.startReading())
            var lastRange: (Int, Int)?
            while let sample = frames.copyNextSampleBuffer() {
                if let pixel = CMSampleBufferGetImageBuffer(sample) { lastRange = brightnessRange(pixel) }
            }
            XCTAssertNotNil(lastRange, "The recording should contain a decodable video frame")
            if let lastRange { NSLog("[FoLogCameraTest] decoded brightness range=%d..%d", lastRange.0, lastRange.1) }
        }
        #endif
    }
    func testPhysicalCameraRecordsWithoutBackground() async throws {
        try await verifyPhysicalCameraRecording(pauseAndResume: false)
    }
    func testPhysicalCameraRecordsAfterPauseAndResume() async throws {
        try await verifyPhysicalCameraRecording(pauseAndResume: true)
    }
    func testDayCompositionAndImportedBGMAreExported() async throws {
        let first = UUID(), second = UUID()
        defer { remove(first); remove(second) }
        let a = try await clip(first), b = try await clip(second)
        let videos = try [XCTUnwrap(ClipFiles.existing(a.video)), XCTUnwrap(ClipFiles.existing(b.video))]
        let silent = try await ClipExporter.export(videos: videos)
        defer { try? FileManager.default.removeItem(at: silent) }
        let silentAsset = AVURLAsset(url: silent)
        let silentAudio = try await silentAsset.loadTracks(withMediaType: .audio)
        XCTAssertTrue(silentAudio.isEmpty)
        let duration = try await silentAsset.load(.duration).seconds
        XCTAssertEqual(duration, a.duration + b.duration, accuracy: 0.07)
        // A local PCM fixture: no network or subscription service is involved.
        let wav = URL.temporaryDirectory.appending(path: "\(UUID()).wav")
        let sampleCount = 8_000
        var bytes = Data()
        func ascii(_ text: String) { bytes.append(contentsOf: text.utf8) }
        func u32(_ x: UInt32) { var v = x.littleEndian; withUnsafeBytes(of: &v) { bytes.append(contentsOf: $0) } }
        func u16(_ x: UInt16) { var v = x.littleEndian; withUnsafeBytes(of: &v) { bytes.append(contentsOf: $0) } }
        ascii("RIFF"); u32(UInt32(36 + sampleCount * 2)); ascii("WAVEfmt "); u32(16)
        u16(1); u16(1); u32(8_000); u32(16_000); u16(2); u16(16)
        ascii("data"); u32(UInt32(sampleCount * 2))
        for sample in 0..<sampleCount { u16(UInt16(bitPattern: Int16(sin(Double(sample) * 2 * .pi * 220 / 8_000) * 5_000))) }
        try bytes.write(to: wav)
        defer { try? FileManager.default.removeItem(at: wav) }
        let imported = try await ClipExporter.importAudio(wav)
        let audioURL = try XCTUnwrap(ClipFiles.existing(imported))
        defer { try? FileManager.default.removeItem(at: audioURL) }
        let mixed = try await ClipExporter.export(videos: videos, music: audioURL)
        defer { try? FileManager.default.removeItem(at: mixed) }
        let mixedAsset = AVURLAsset(url: mixed)
        let mixedAudio = try await mixedAsset.loadTracks(withMediaType: .audio)
        XCTAssertEqual(mixedAudio.count, 1)
        let mixedDuration = try await mixedAsset.load(.duration).seconds
        XCTAssertEqual(mixedDuration, duration, accuracy: 0.07)
        do {
            _ = try await ClipExporter.export(videos: videos, music: videos[0])
            XCTFail("A video-only asset must not be accepted as BGM")
        } catch ClipError.noAudio {
            // A failed music edit must leave the original recording playable.
            let sourceDuration = try await AVURLAsset(url: videos[0]).load(.duration).seconds
            XCTAssertEqual(sourceDuration, a.duration, accuracy: 0.04)
        }
    }
    @MainActor func testCaptionCorrectionsAndLikesPersistWithoutSharing() throws {
        let store = try ModelContainer(for: FocusSession.self, DeskObservation.self,
            configurations: .init(isStoredInMemoryOnly: true))
        let context = store.mainContext
        let session = FocusSession(targetMinutes: 25)
        session.observations = [DeskObservation(offset: 0, result: .init(activity: .study, subject: .math))]
        context.insert(session)
        XCTAssertEqual(session.displayCaption, ClipCaption.session(subject: .math))
        session.plannedSubject = Subject.english.rawValue
        XCTAssertEqual(session.displayCaption, ClipCaption.session(subject: .english))
        session.clipCaption = "英語の続き 📖"; session.clipLiked = true
        session.dayCaption = "今日の2本 📚"; session.dayMusicFile = "music-fixture.wav"
        try context.save()
        let fetched = try XCTUnwrap(context.fetch(FetchDescriptor<FocusSession>()).first)
        XCTAssertEqual(fetched.clipCaption, "英語の続き 📖")
        XCTAssertEqual(fetched.clipLiked, true)
        XCTAssertEqual(fetched.dayCaption, "今日の2本 📚")
        XCTAssertEqual(fetched.dayMusicFile, "music-fixture.wav")
        XCTAssertFalse(fetched.shared)
        XCTAssertNil(fetched.videoFile)
        XCTAssertEqual(ClipCaption.day(subjects: [.math, .math, .unknown, .english]),
                       String(localized: "Today: \(Subject.math.label) & \(Subject.english.label) 📚"))
        XCTAssertNil(ClipFiles.url("../private.mp4"))
        XCTAssertEqual(clipDuration(4500), DurationCopy.hoursAndMinutes(75))
    }

    func testClipCompositionBuildsInMemoryAndPassthroughExportsJoinedVideos() async throws {
        let first = UUID(), second = UUID()
        defer { remove(first); remove(second) }
        let a = try await clip(first), b = try await clip(second)
        let videos = try [XCTUnwrap(ClipFiles.existing(a.video)), XCTUnwrap(ClipFiles.existing(b.video))]
        let composition = try await ClipExporter.compose(videos: videos)
        let compDuration = try await composition.load(.duration).seconds
        XCTAssertEqual(compDuration, a.duration + b.duration, accuracy: 0.07)
        let exported = try await ClipExporter.export(videos: videos)
        defer { try? FileManager.default.removeItem(at: exported) }
        let exportedDuration = try await AVURLAsset(url: exported).load(.duration).seconds
        XCTAssertEqual(exportedDuration, a.duration + b.duration, accuracy: 0.07)
    }

    private func solidPixel(red: CGFloat, green: CGFloat, blue: CGFloat) throws -> CVPixelBuffer {
        var buffer: CVPixelBuffer?
        let result = CVPixelBufferCreate(nil, 720, 1280, kCVPixelFormatType_32BGRA,
            [kCVPixelBufferIOSurfacePropertiesKey as String: [:]] as CFDictionary, &buffer)
        XCTAssertEqual(result, kCVReturnSuccess)
        let pixel = try XCTUnwrap(buffer)
        CIContext().render(CIImage(color: .init(red: red, green: green, blue: blue))
            .cropped(to: .init(x: 0, y: 0, width: 720, height: 1280)), to: pixel)
        return pixel
    }

    func testTimelapseReplacesDarkInitialThumbnailWithBrighterFrame() async throws {
        let id = UUID(); defer { remove(id) }
        let writer = try TimelapseWriter(id: id)
        let dark = try solidPixel(red: 0, green: 0, blue: 0)
        let bright = try solidPixel(red: 0.2, green: 0.3, blue: 0.9)
        writer.resume(at: 100)
        writer.append(dark, at: 100)
        let initialURL = try XCTUnwrap(ClipFiles.existing(ClipFiles.thumbnail(id).lastPathComponent))
        let initialLuma = try XCTUnwrap(TimelapseWriter.averageLuma(ofImageAt: initialURL))
        XCTAssertLessThan(initialLuma, TimelapseWriter.darkThumbnailThreshold)
        try await Task.sleep(for: .milliseconds(30))
        writer.append(bright, at: 105)
        let result: RecordedClip? = try await withCheckedThrowingContinuation { continuation in
            writer.finish(at: 110) { continuation.resume(with: $0) }
        }
        let output = try XCTUnwrap(result)
        let finalURL = try XCTUnwrap(ClipFiles.existing(output.thumbnail))
        let finalLuma = try XCTUnwrap(TimelapseWriter.averageLuma(ofImageAt: finalURL))
        XCTAssertGreaterThanOrEqual(finalLuma, TimelapseWriter.darkThumbnailThreshold)
    }

    func testTimelapseKeepsDarkThumbnailWhenAllFramesAreDark() async throws {
        let id = UUID(); defer { remove(id) }
        let writer = try TimelapseWriter(id: id)
        let dark = try solidPixel(red: 0, green: 0, blue: 0)
        writer.resume(at: 100)
        writer.append(dark, at: 100)
        try await Task.sleep(for: .milliseconds(30))
        writer.append(dark, at: 105)
        let result: RecordedClip? = try await withCheckedThrowingContinuation { continuation in
            writer.finish(at: 110) { continuation.resume(with: $0) }
        }
        let output = try XCTUnwrap(result)
        XCTAssertNotNil(ClipFiles.existing(output.thumbnail))
    }

    @MainActor func testSavedThumbnailRepairUpdatesOnlyCoverAndSkipsPreviouslyCheckedFiles() async throws {
        let mixedID = UUID(), darkID = UUID(), invalidID = UUID(), brightID = UUID()
        let ids = [mixedID, darkID, invalidID, brightID]
        let suite = "SavedThumbnailRepairTests-\(UUID())"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer {
            ids.forEach(remove)
            defaults.removePersistentDomain(forName: suite)
        }
        let store = try ModelContainer(for: FocusSession.self, DeskObservation.self,
            configurations: .init(isStoredInMemoryOnly: true))
        let context = store.mainContext
        let black = try solidPixel(red: 0, green: 0, blue: 0)
        let bright = try pixel()
        func record(_ id: UUID, later: CVPixelBuffer) async throws {
            let writer = try TimelapseWriter(id: id)
            writer.resume(at: 100)
            writer.append(black, at: 100)
            try await Task.sleep(for: .milliseconds(30))
            writer.append(later, at: 105)
            let result: RecordedClip? = try await withCheckedThrowingContinuation { continuation in
                writer.finish(at: 110) { continuation.resume(with: $0) }
            }
            XCTAssertNotNil(result)
        }
        try await record(mixedID, later: bright)
        try await record(darkID, later: black)
        _ = try await clip(brightID)
        let blackJPEG = try Data(contentsOf: ClipFiles.thumbnail(darkID))
        try blackJPEG.write(to: ClipFiles.thumbnail(mixedID), options: .atomic)
        try blackJPEG.write(to: ClipFiles.thumbnail(invalidID), options: .atomic)
        try Data("invalid MP4".utf8).write(to: ClipFiles.video(invalidID))
        let sessions = ids.map { id in
            let session = FocusSession(targetMinutes: 25)
            session.endedAt = .now; session.state = "finished"
            session.videoFile = ClipFiles.video(id).lastPathComponent
            session.thumbnailFile = ClipFiles.thumbnail(id).lastPathComponent
            context.insert(session)
            return session
        }
        try context.save()
        let originalVideos = try ids.map { try Data(contentsOf: ClipFiles.video($0)) }
        let originalCovers = try ids.map { try Data(contentsOf: ClipFiles.thumbnail($0)) }

        await SavedThumbnailRepair.repair(in: context, defaults: defaults)
        let repaired = try XCTUnwrap(sessions[0].thumbnailURL)
        defer { if repaired != ClipFiles.thumbnail(mixedID) { try? FileManager.default.removeItem(at: repaired) } }
        XCTAssertNotEqual(repaired, ClipFiles.thumbnail(mixedID))
        XCTAssertGreaterThanOrEqual(try XCTUnwrap(TimelapseWriter.averageLuma(ofImageAt: repaired)),
                                    TimelapseWriter.darkThumbnailThreshold)
        for (index, id) in ids.enumerated() {
            XCTAssertEqual(sessions[index].videoURL, ClipFiles.video(id))
            XCTAssertEqual(try Data(contentsOf: ClipFiles.video(id)), originalVideos[index])
            XCTAssertEqual(try Data(contentsOf: ClipFiles.thumbnail(id)), originalCovers[index])
            if index > 0 { XCTAssertEqual(sessions[index].thumbnailURL, ClipFiles.thumbnail(id)) }
        }
        let checked = try XCTUnwrap(defaults.dictionary(forKey: "savedThumbnailRepair.v1"))
        XCTAssertNotNil(checked[sessions[0].id.uuidString])
        XCTAssertNotNil(checked[sessions[1].id.uuidString])
        XCTAssertNil(checked[sessions[2].id.uuidString])
        XCTAssertNotNil(checked[sessions[3].id.uuidString])
        await SavedThumbnailRepair.repair(in: context, defaults: defaults)
        XCTAssertEqual(sessions[0].thumbnailURL, repaired)
        XCTAssertEqual(sessions[1].thumbnailURL, ClipFiles.thumbnail(darkID))
    }

    func testSegmentJoinPrefersNonDarkThumbnail() async throws {
        let darkID = UUID(), brightID = UUID()
        var joinedURL: URL?
        defer {
            remove(darkID); remove(brightID)
            if let joinedURL { try? FileManager.default.removeItem(at: joinedURL) }
        }
        let darkWriter = try TimelapseWriter(id: darkID)
        darkWriter.resume(at: 100)
        darkWriter.append(try solidPixel(red: 0, green: 0, blue: 0), at: 100)
        let rawDark: RecordedClip? = try await withCheckedThrowingContinuation { continuation in
            darkWriter.finish(at: 105) { continuation.resume(with: $0) }
        }
        let darkClip = try XCTUnwrap(rawDark)
        let brightClip = try await clip(brightID)
        let rawJoined = try await ClipSegmentJoiner.join([darkClip, brightClip])
        let joined = try XCTUnwrap(rawJoined)
        joinedURL = ClipFiles.existing(joined.video)
        XCTAssertEqual(joined.thumbnail, brightClip.thumbnail)
        let discarded = Set(joined.discardAfterSave)
        XCTAssertTrue(discarded.contains(try XCTUnwrap(darkClip.thumbnail)))
        XCTAssertFalse(discarded.contains(try XCTUnwrap(brightClip.thumbnail)))
    }

    @MainActor func testClipAudioSessionActivatesDeactivatesAndRestoresAmbient() async {
        let controller = AudioSessionSpy()
        let session = ClipAudioSession(controller: controller, retryDelays: [])
        let owner = UUID()

        await session.activate(owner: owner)
        let deactivated = await session.deactivate(owner: owner)

        XCTAssertTrue(deactivated)
        XCTAssertEqual(controller.events, [
            .category(.playback, .moviePlayback, []),
            .active(true, []),
            .active(false, .notifyOthersOnDeactivation),
            .category(.ambient, .default, [])
        ])
    }

    @MainActor func testClipAudioSessionRetriesDeactivationWhileBusyAndRecoversAfterTeardown() async {
        let busyError = NSError(domain: NSOSStatusErrorDomain, code: AVAudioSession.ErrorCode.isBusy.rawValue)

        // (a) Succeeds once AVAudioSession stops reporting isBusy during retries.
        let transientSpy = AudioSessionSpy(deactivationFailuresBeforeSuccess: 2, error: busyError)
        let transientSession = ClipAudioSession(controller: transientSpy, retryDelays: [.milliseconds(1), .milliseconds(1), .milliseconds(1)])
        let transientOwner = UUID()
        await transientSession.activate(owner: transientOwner)
        let recovered = await transientSession.deactivate(owner: transientOwner)
        XCTAssertTrue(recovered)
        XCTAssertEqual(transientSpy.events, [
            .category(.playback, .moviePlayback, []),
            .active(true, []),
            .active(false, .notifyOthersOnDeactivation),
            .active(false, .notifyOthersOnDeactivation),
            .active(false, .notifyOthersOnDeactivation),
            .category(.ambient, .default, [])
        ])

        // (b) Exhausting retries keeps ownership so a later teardown deactivation succeeds.
        let persistentSpy = AudioSessionSpy(deactivationFailuresBeforeSuccess: 2, error: busyError)
        let persistentSession = ClipAudioSession(controller: persistentSpy, retryDelays: [.milliseconds(1)])
        let persistentOwner = UUID()
        await persistentSession.activate(owner: persistentOwner)
        let firstAttempt = await persistentSession.deactivate(owner: persistentOwner)
        XCTAssertFalse(firstAttempt)
        XCTAssertEqual(persistentSpy.events.last, .active(false, .notifyOthersOnDeactivation))

        let teardownAttempt = await persistentSession.deactivate(owner: persistentOwner)
        XCTAssertTrue(teardownAttempt)
        XCTAssertEqual(persistentSpy.events.suffix(2), [
            .active(false, .notifyOthersOnDeactivation),
            .category(.ambient, .default, [])
        ])
    }

    @MainActor func testClipAudioSessionRejectsStaleActivateAfterDeactivateAndAllowsNewPlayback() async {
        let controller = AudioSessionSpy()
        let session = ClipAudioSession(controller: controller, retryDelays: [])
        let owner = UUID()

        // Simulate actor reentrancy: deactivate (seq 2) reaches the worker before activate (seq 1).
        _ = await session.worker.deactivate(owner: owner, sequence: 2)
        await session.worker.activate(owner: owner, sequence: 1)
        XCTAssertTrue(controller.events.isEmpty)

        // A fresh playback request has its own owner and a newer sequence.
        await session.worker.activate(owner: UUID(), sequence: 3)
        XCTAssertEqual(controller.events, [
            .category(.playback, .moviePlayback, []),
            .active(true, [])
        ])
    }

    @MainActor func testClipAudioSessionIgnoresLateCleanupFromPreviousPlaybackRequest() async {
        let controller = AudioSessionSpy()
        let session = ClipAudioSession(controller: controller, retryDelays: [])
        let previousOwner = UUID()
        let resumedOwner = UUID()

        await session.activate(owner: previousOwner)
        session.enqueueDeactivate(owner: previousOwner)
        await session.activate(owner: resumedOwner)
        controller.reset()

        let staleCleanup = await session.deactivate(owner: previousOwner)
        XCTAssertFalse(staleCleanup)
        XCTAssertTrue(controller.events.isEmpty)

        let resumedCleanup = await session.deactivate(owner: resumedOwner)
        XCTAssertTrue(resumedCleanup)
        XCTAssertEqual(controller.events, [
            .active(false, .notifyOthersOnDeactivation),
            .category(.ambient, .default, [])
        ])
    }

    @MainActor func testClipAudioSessionPrepareAmbientReleasesStalePlaybackWithoutReactivating() async {
        let controller = AudioSessionSpy()
        let session = ClipAudioSession(controller: controller, retryDelays: [])

        // While idle, prepareAmbient only sets .ambient without calling setActive.
        await session.prepareAmbient()
        XCTAssertEqual(controller.events, [
            .category(.ambient, .default, [])
        ])

        // When exclusive playback is still active, prepareAmbient deactivates it first.
        let owner = UUID()
        await session.activate(owner: owner)
        controller.reset()
        await session.prepareAmbient()
        XCTAssertEqual(controller.events, [
            .active(false, .notifyOthersOnDeactivation),
            .category(.ambient, .default, [])
        ])
    }

    @MainActor func testCameraServiceConfiguresAudioSessionForBackgroundMusicCoexistence() {
        let camera = CameraService()
        XCTAssertTrue(camera.session.usesApplicationAudioSession)
        XCTAssertFalse(camera.session.automaticallyConfiguresApplicationAudioSession)
        XCTAssertTrue(camera.session.configuresApplicationAudioSessionToMixWithOthers)
    }

    @MainActor func testCameraFacingDefaultsToBackAndPersistsSelection() throws {
        let suite = "FoLogTests.CameraFacing.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }

        XCTAssertEqual(CameraFacing.load(from: defaults), .back)
        XCTAssertEqual(CameraFacing.back.toggled, .front)
        XCTAssertEqual(CameraFacing.front.toggled, .back)
        XCTAssertEqual(CameraService(defaults: defaults).facing, .back)

        CameraFacing.front.save(to: defaults)
        XCTAssertEqual(CameraFacing.load(from: defaults), .front)
        XCTAssertEqual(CameraService(defaults: defaults).facing, .front)

        CameraFacing.back.save(to: defaults)
        XCTAssertEqual(CameraFacing.load(from: defaults), .back)
        XCTAssertEqual(CameraService(defaults: defaults).facing, .back)
    }

    func testPreferredSessionPresetPrioritizes1080pThen720pThenMedium() {
        XCTAssertEqual(CameraService.preferredSessionPreset(supported: { $0 == .hd1920x1080 || $0 == .hd1280x720 || $0 == .medium }), .hd1920x1080)
        XCTAssertEqual(CameraService.preferredSessionPreset(supported: { $0 == .hd1280x720 || $0 == .medium }), .hd1280x720)
        XCTAssertEqual(CameraService.preferredSessionPreset(supported: { $0 == .medium }), .medium)
        XCTAssertNil(CameraService.preferredSessionPreset(supported: { _ in false }))
    }

    func testTimelapseWrites1080x1920PortraitVideoTrack() async throws {
        let id = UUID(); defer { remove(id) }
        let output = try await clip(id)
        let url = try XCTUnwrap(ClipFiles.existing(output.video))
        let tracks = try await AVURLAsset(url: url).loadTracks(withMediaType: .video)
        let track = try XCTUnwrap(tracks.first)
        let size = try await track.load(.naturalSize)
        XCTAssertEqual(size.width, CGFloat(TimelapseWriter.outputWidth))
        XCTAssertEqual(size.height, CGFloat(TimelapseWriter.outputHeight))
    }

    func testOnboardingStepOrderIncludesFocusBeforeSetup() {
        XCTAssertEqual(OnboardingStep.allCases, [.intro, .focus, .name, .model, .support, .goal, .ready])
        XCTAssertNil(OnboardingStep.intro.setupIndex)
        XCTAssertNil(OnboardingStep.focus.setupIndex)
        XCTAssertEqual(OnboardingStep.name.setupIndex, 0)
        XCTAssertEqual(OnboardingStep.model.setupIndex, 1)
        XCTAssertEqual(OnboardingStep.support.setupIndex, 2)
        XCTAssertEqual(OnboardingStep.goal.setupIndex, 3)
        XCTAssertEqual(OnboardingStep.ready.setupIndex, 3)
    }
}

private final class AudioSessionSpy: AudioSessionControlling, @unchecked Sendable {
    enum Event: Equatable {
        case category(AVAudioSession.Category, AVAudioSession.Mode, AVAudioSession.CategoryOptions)
        case active(Bool, AVAudioSession.SetActiveOptions)
    }

    private let lock = NSLock()
    private var recorded: [Event] = []
    private var remainingDeactivationFailures: Int
    private let failureError: Error?

    init(deactivationFailuresBeforeSuccess: Int = 0, error: Error? = nil) {
        self.remainingDeactivationFailures = deactivationFailuresBeforeSuccess
        self.failureError = error
    }

    var events: [Event] {
        lock.lock(); defer { lock.unlock() }
        return recorded
    }

    func reset() {
        lock.lock(); defer { lock.unlock() }
        recorded.removeAll()
    }

    func setCategory(_ category: AVAudioSession.Category, mode: AVAudioSession.Mode, options: AVAudioSession.CategoryOptions) throws {
        lock.lock(); defer { lock.unlock() }
        recorded.append(.category(category, mode, options))
    }

    func setActive(_ active: Bool, options: AVAudioSession.SetActiveOptions) throws {
        lock.lock(); defer { lock.unlock() }
        recorded.append(.active(active, options))
        if !active, remainingDeactivationFailures > 0, let failureError {
            remainingDeactivationFailures -= 1
            throw failureError
        }
    }
}
