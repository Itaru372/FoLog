import AVFoundation
import Foundation

struct CompressedShareVideo: Sendable, Equatable {
    let fileURL: URL
    let durationMs: Int
    let byteSize: Int
}

protocol VideoShareCompressing: Sendable {
    func compress(sourceURL: URL) async throws -> CompressedShareVideo
}

struct VideoShareCompressor: VideoShareCompressing {
    func compress(sourceURL: URL) async throws -> CompressedShareVideo {
        try await Self.compress(
            sourceURL: sourceURL,
            maxDuration: VideoShareLimits.maxDurationSeconds,
            targetBytes: VideoShareLimits.targetVideoBytes,
            maxBytes: VideoShareLimits.maxPlaintextBytes
        )
    }

    static func compress(
        sourceURL: URL,
        maxDuration: Double = VideoShareLimits.maxDurationSeconds,
        targetBytes: Int = VideoShareLimits.targetVideoBytes,
        maxBytes: Int = VideoShareLimits.maxPlaintextBytes
    ) async throws -> CompressedShareVideo {
        let sourceAsset = AVURLAsset(url: sourceURL)
        guard let sourceTrack = try await sourceAsset.loadTracks(withMediaType: .video).first else {
            throw VideoShareError.compressionFailed
        }
        let sourceDuration = try await sourceAsset.load(.duration)
        let sourceSeconds = sourceDuration.seconds
        guard sourceDuration.isNumeric, sourceSeconds.isFinite, sourceSeconds >= 0.1 else {
            throw VideoShareError.compressionFailed
        }

        let naturalSize = try await sourceTrack.load(.naturalSize)
        let preferredTransform = try await sourceTrack.load(.preferredTransform)
        let transformedRect = CGRect(origin: .zero, size: naturalSize).applying(preferredTransform)
        let displaySize = CGSize(width: abs(transformedRect.width), height: abs(transformedRect.height))
        guard displaySize.width > 0, displaySize.height > 0 else {
            throw VideoShareError.compressionFailed
        }

        let composition = AVMutableComposition()
        guard let videoTrack = composition.addMutableTrack(withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid) else {
            throw VideoShareError.compressionFailed
        }
        try videoTrack.insertTimeRange(CMTimeRange(start: .zero, duration: sourceDuration), of: sourceTrack, at: .zero)

        let outputDuration: Double
        if sourceSeconds > maxDuration {
            let scaledDuration = CMTime(seconds: maxDuration, preferredTimescale: 600)
            videoTrack.scaleTimeRange(CMTimeRange(start: .zero, duration: sourceDuration), toDuration: scaledDuration)
            outputDuration = maxDuration
        } else {
            outputDuration = sourceSeconds
        }

        let firstSize = targetDimensions(for: displaySize, portraitCap: CGSize(width: 540, height: 960), minShortEdge: 360)
        let baseBitrate = min(900_000, max(280_000, Int(Double(targetBytes) * 8.0 * 0.88 / max(1.0, outputDuration))))

        let firstURL = try await transcode(
            composition: composition,
            videoTrack: videoTrack,
            naturalSize: naturalSize,
            preferredTransform: preferredTransform,
            outputSize: firstSize,
            bitrate: baseBitrate,
            duration: CMTime(seconds: outputDuration, preferredTimescale: 600)
        )
        let firstBytes = fileSize(at: firstURL)
        if firstBytes > 0, firstBytes <= maxBytes {
            return CompressedShareVideo(
                fileURL: firstURL,
                durationMs: max(100, min(11_000, Int((outputDuration * 1000).rounded()))),
                byteSize: firstBytes
            )
        }
        try? FileManager.default.removeItem(at: firstURL)

        let secondCap = CGSize(width: max(360, firstSize.width * 0.8), height: max(360, firstSize.height * 0.8))
        let secondSize = targetDimensions(for: displaySize, portraitCap: secondCap, minShortEdge: 360)
        let scaleRatio = min(1.0, Double(maxBytes) * 0.72 / Double(max(1, firstBytes)))
        let secondBitrate = max(180_000, Int(Double(baseBitrate) * scaleRatio * 0.9))

        let secondURL = try await transcode(
            composition: composition,
            videoTrack: videoTrack,
            naturalSize: naturalSize,
            preferredTransform: preferredTransform,
            outputSize: secondSize,
            bitrate: secondBitrate,
            duration: CMTime(seconds: outputDuration, preferredTimescale: 600)
        )
        let secondBytes = fileSize(at: secondURL)
        guard secondBytes > 0, secondBytes <= maxBytes else {
            try? FileManager.default.removeItem(at: secondURL)
            throw VideoShareError.videoTooLarge
        }

        return CompressedShareVideo(
            fileURL: secondURL,
            durationMs: max(100, min(11_000, Int((outputDuration * 1000).rounded()))),
            byteSize: secondBytes
        )
    }

    private static func fileSize(at url: URL) -> Int {
        (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
    }

    private static func even(_ value: CGFloat, minimum: CGFloat = 2) -> CGFloat {
        let clamped = max(minimum, value)
        let rounded = (clamped / 2.0).rounded() * 2.0
        return max(minimum, rounded)
    }

    private static func targetDimensions(for displaySize: CGSize, portraitCap: CGSize, minShortEdge: CGFloat) -> CGSize {
        let isLandscape = displaySize.width > displaySize.height
        let capWidth = isLandscape ? max(portraitCap.width, portraitCap.height) : min(portraitCap.width, portraitCap.height)
        let capHeight = isLandscape ? min(portraitCap.width, portraitCap.height) : max(portraitCap.width, portraitCap.height)
        let fitScale = min(1.0, min(capWidth / displaySize.width, capHeight / displaySize.height))
        var width = displaySize.width * fitScale
        var height = displaySize.height * fitScale
        let shortEdge = min(width, height)
        if shortEdge < minShortEdge, min(displaySize.width, displaySize.height) >= minShortEdge {
            let upScale = minShortEdge / shortEdge
            width *= upScale
            height *= upScale
        }
        return CGSize(width: even(width), height: even(height))
    }

    private static func normalizedTransform(
        naturalSize: CGSize,
        preferredTransform: CGAffineTransform,
        targetSize: CGSize
    ) -> CGAffineTransform {
        let rect = CGRect(origin: .zero, size: naturalSize).applying(preferredTransform)
        let shifted = preferredTransform.concatenating(CGAffineTransform(translationX: -rect.minX, y: -rect.minY))
        let scale = max(targetSize.width / max(1, rect.width), targetSize.height / max(1, rect.height))
        let scaled = shifted.concatenating(CGAffineTransform(scaleX: scale, y: scale))
        let tx = (targetSize.width - rect.width * scale) / 2.0
        let ty = (targetSize.height - rect.height * scale) / 2.0
        return scaled.concatenating(CGAffineTransform(translationX: tx, y: ty))
    }

    private static func transcode(
        composition: AVMutableComposition,
        videoTrack: AVMutableCompositionTrack,
        naturalSize: CGSize,
        preferredTransform: CGAffineTransform,
        outputSize: CGSize,
        bitrate: Int,
        duration: CMTime
    ) async throws -> URL {
        let destination = URL.temporaryDirectory.appending(path: "FoLog-Share-\(UUID().uuidString).mp4")
        let reader: AVAssetReader
        let writer: AVAssetWriter
        do {
            reader = try AVAssetReader(asset: composition)
            writer = try AVAssetWriter(outputURL: destination, fileType: .mp4)
        } catch {
            throw VideoShareError.compressionFailed
        }
        writer.shouldOptimizeForNetworkUse = true

        let videoComposition = AVMutableVideoComposition()
        videoComposition.renderSize = outputSize
        videoComposition.frameDuration = CMTime(value: 1, timescale: 30)
        let instruction = AVMutableVideoCompositionInstruction()
        instruction.timeRange = CMTimeRange(start: .zero, duration: duration)
        let layerInstruction = AVMutableVideoCompositionLayerInstruction(assetTrack: videoTrack)
        layerInstruction.setTransform(
            normalizedTransform(naturalSize: naturalSize, preferredTransform: preferredTransform, targetSize: outputSize),
            at: .zero
        )
        instruction.layerInstructions = [layerInstruction]
        videoComposition.instructions = [instruction]

        let readerOutput = AVAssetReaderVideoCompositionOutput(
            videoTracks: [videoTrack],
            videoSettings: [
                kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA
            ]
        )
        readerOutput.videoComposition = videoComposition
        readerOutput.alwaysCopiesSampleData = false
        guard reader.canAdd(readerOutput) else { throw VideoShareError.compressionFailed }
        reader.add(readerOutput)

        let writerInput = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264,
            AVVideoWidthKey: Int(outputSize.width),
            AVVideoHeightKey: Int(outputSize.height),
            AVVideoCompressionPropertiesKey: [
                AVVideoAverageBitRateKey: bitrate,
                AVVideoProfileLevelKey: AVVideoProfileLevelH264HighAutoLevel,
                AVVideoMaxKeyFrameIntervalKey: 60
            ]
        ])
        writerInput.expectsMediaDataInRealTime = false
        guard writer.canAdd(writerInput) else { throw VideoShareError.compressionFailed }
        writer.add(writerInput)

        guard writer.startWriting(), reader.startReading() else {
            try? FileManager.default.removeItem(at: destination)
            throw VideoShareError.compressionFailed
        }
        writer.startSession(atSourceTime: .zero)

        let queue = DispatchQueue(label: "jp.folog.video-share-compress")
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            let lock = NSLock()
            var resumed = false
            func finish(_ result: Result<Void, Error>) {
                lock.lock()
                let shouldResume = !resumed
                resumed = true
                lock.unlock()
                guard shouldResume else { return }
                if case .failure = result {
                    try? FileManager.default.removeItem(at: destination)
                }
                continuation.resume(with: result)
            }

            writerInput.requestMediaDataWhenReady(on: queue) {
                while writerInput.isReadyForMoreMediaData {
                    if let sample = readerOutput.copyNextSampleBuffer() {
                        if !writerInput.append(sample) {
                            reader.cancelReading()
                            writer.cancelWriting()
                            finish(.failure(VideoShareError.compressionFailed))
                            return
                        }
                    } else {
                        writerInput.markAsFinished()
                        if reader.status == .failed {
                            writer.cancelWriting()
                            finish(.failure(VideoShareError.compressionFailed))
                            return
                        }
                        writer.finishWriting {
                            if writer.status == .completed {
                                finish(.success(()))
                            } else {
                                finish(.failure(VideoShareError.compressionFailed))
                            }
                        }
                        return
                    }
                }
            }
        }
        return destination
    }
}
