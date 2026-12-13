import Accelerate
import CoreImage
import Foundation
#if canImport(ScreenCaptureKit)
import ScreenCaptureKit
#endif

// The screen of whatever app is in front during a session. Frames stay in memory and are never stored.
@MainActor protocol ScreenSource: AnyObject {
    var isAvailable: Bool { get }
    var onStopped: (() -> Void)? { get set }
    // Asks through the system picker; true once the whole screen is being shared.
    func start() async -> Bool
    func stop()
    // The current screen as square RGB, or nil while nothing has been delivered.
    func frame() async -> Data?
}

enum ScreenSources {
    @MainActor static func system() -> (any ScreenSource)? {
        // The Simulator has no screen sharing; a real iPhone needs iOS 27.
        #if canImport(ScreenCaptureKit)
        if #available(iOS 27.0, *) { return ScreenCaptureService() }
        #endif
        return nil
    }
}

#if canImport(ScreenCaptureKit)
// Only the newest frame is kept. It is replaced as the screen changes and dropped when sharing ends.
private final class LatestFrame: @unchecked Sendable {
    private let lock = NSLock()
    private var buffer: CVPixelBuffer?
    func store(_ new: CVPixelBuffer?) { lock.lock(); buffer = new; lock.unlock() }
    func take() -> CVPixelBuffer? { lock.lock(); defer { lock.unlock() }; return buffer }
}

@available(iOS 27.0, *)
@MainActor final class ScreenCaptureService: NSObject, ScreenSource {
    var onStopped: (() -> Void)?
    private var stream: SCStream?
    private var waiting: CheckedContinuation<SCContentFilter?, Never>?
    private var starting = false
    private var startRevision = UUID()
    private let latest = LatestFrame()
    private let queue = DispatchQueue(label: "jp.folog.screen")
    private lazy var receiver = Receiver(latest: latest) { [weak self] in
        Task { @MainActor in self?.ended() }
    }

    var isAvailable: Bool { SCContentSharingPicker.shared.isAvailable }

    func start() async -> Bool {
        guard stream == nil, waiting == nil, !starting, isAvailable else { return stream != nil }
        starting = true
        let revision = UUID()
        startRevision = revision
        defer { starting = false }
        let picker = SCContentSharingPicker.shared
        var configuration = SCContentSharingPickerConfiguration()
        configuration.showsMicrophoneControl = false
        picker.defaultConfiguration = configuration
        picker.add(receiver)
        picker.isActive = true
        let filter = await withCheckedContinuation { continuation in
            waiting = continuation
            receiver.setPicked { [weak self] filter in
                Task { @MainActor in
                    guard let self, let waiting = self.waiting else { return }
                    self.waiting = nil
                    waiting.resume(returning: filter)
                }
            }
            picker.present(using: .display)
        }
        // Another app is only in view when the whole display is shared.
        guard startRevision == revision, let filter, filter.style == .display else { release(); return false }
        let settings = SCStreamConfiguration()
        let scale = CGFloat(CameraService.dimension) / max(1, max(filter.contentRect.width, filter.contentRect.height))
        settings.width = max(1, Int(filter.contentRect.width * scale))
        settings.height = max(1, Int(filter.contentRect.height * scale))
        settings.capturesAudio = false
        let stream = SCStream(filter: filter, configuration: settings, delegate: receiver)
        do {
            try stream.addStreamOutput(receiver, type: .screen, sampleHandlerQueue: queue)
            try await stream.startCapture()
        } catch { release(); return false }
        guard startRevision == revision else {
            Task { try? await stream.stopCapture() }
            release()
            return false
        }
        self.stream = stream
        return true
    }

    func stop() {
        startRevision = UUID()
        guard let stream else { release(); return }
        self.stream = nil
        release()
        Task { try? await stream.stopCapture() }
    }

    func frame() async -> Data? {
        guard stream != nil, let buffer = latest.take() else { return nil }
        return await Task.detached(priority: .utility) { Self.squareRGB(buffer) }.value
    }

    private func ended() {
        guard stream != nil else { return }
        stream = nil
        release()
        onStopped?()
    }

    private func release() {
        latest.store(nil)
        receiver.setPicked(nil)
        let picker = SCContentSharingPicker.shared
        picker.remove(receiver)
        picker.isActive = false
        if let waiting { self.waiting = nil; waiting.resume(returning: nil) }
    }

    private static let softwareContext = CIContext(options: [.cacheIntermediates: false, .useSoftwareRenderer: true])

    // Fits the screen inside the square the model reads, on black.
    nonisolated private static func squareRGB(_ buffer: CVPixelBuffer) -> Data {
        RGBFrameConverter.squareRGB(from: CIImage(cvPixelBuffer: buffer), dimension: CameraService.dimension, context: softwareContext)
    }

    // Callbacks arrive off the main actor; this object only forwards them.
    private final class Receiver: NSObject, SCContentSharingPickerObserver, SCStreamDelegate, SCStreamOutput, @unchecked Sendable {
        private let lock = NSLock()
        private var picked: ((SCContentFilter?) -> Void)?
        private let latest: LatestFrame
        private let stopped: () -> Void
        init(latest: LatestFrame, stopped: @escaping () -> Void) { self.latest = latest; self.stopped = stopped }

        func setPicked(_ handler: ((SCContentFilter?) -> Void)?) { lock.withLock { picked = handler } }
        private func deliver(_ filter: SCContentFilter?) {
            let handler = lock.withLock { picked }
            handler?(filter)
        }

        func contentSharingPicker(_ picker: SCContentSharingPicker, didUpdateWith filter: SCContentFilter, for stream: SCStream?) { deliver(filter) }
        func contentSharingPicker(_ picker: SCContentSharingPicker, didCancelFor stream: SCStream?) { deliver(nil) }
        func contentSharingPickerStartDidFailWithError(_ error: any Error) { deliver(nil) }
        func stream(_ stream: SCStream, didOutputSampleBuffer sampleBuffer: CMSampleBuffer, of type: SCStreamOutputType) {
            guard type == .screen, let buffer = sampleBuffer.imageBuffer else { return }
            latest.store(buffer)
        }
        func stream(_ stream: SCStream, didStopWithError error: any Error) { stopped() }
    }
}
#endif
