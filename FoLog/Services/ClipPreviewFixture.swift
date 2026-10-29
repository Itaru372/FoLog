#if DEBUG
import AVFoundation
import UIKit

@MainActor enum ClipPreviewFixture {
    // Generated still-image frames are a visual review fixture, never captured study footage.
    static func prepare(_ sessions: [FocusSession]) async {
        guard ProcessInfo.processInfo.arguments.contains("--design-preview"),
              let image = UIImage(named: "ClipPreview")?.cgImage else { return }
        let pixelImage = CIImage(cgImage: image)
        var buffer: CVPixelBuffer?
        guard CVPixelBufferCreate(nil, image.width, image.height, kCVPixelFormatType_32BGRA,
            [kCVPixelBufferIOSurfacePropertiesKey as String: [:]] as CFDictionary, &buffer) == kCVReturnSuccess,
              let buffer else { return }
        CIContext().render(pixelImage, to: buffer)
        for session in sessions where session.endedAt != nil && session.videoFile == nil {
            do {
                let writer = try TimelapseWriter(id: session.id)
                writer.resume(at: 0)
                // Longer only for the explicit music UI fixture, so pause/seek can be exercised.
                let frameCount = MusicPreviewFixture.enabled ? 300 : 60
                for index in 0..<frameCount {
                    writer.append(buffer, at: Double(index * 5))
                    try? await Task.sleep(for: .milliseconds(6))
                }
                let clip: RecordedClip? = try await withCheckedThrowingContinuation { continuation in
                    writer.finish(at: Double(frameCount * 5)) { continuation.resume(with: $0) }
                }
                session.videoFile = clip?.video; session.thumbnailFile = clip?.thumbnail
                session.videoSeconds = clip?.duration; session.clipState = clip == nil ? nil : "ready"
            } catch { session.clipState = "failed" }
        }
    }
}
#endif
