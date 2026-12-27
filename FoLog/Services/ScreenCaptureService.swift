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
    func setFrameDeliveryEnabled(_ enabled: Bool)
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
    private var enabled = false
    private var buffer: CVPixelBuffer?
    func setEnabled(_ enabled: Bool) {
        lock.lock(); defer { lock.unlock() }
        self.enabled = enabled
        if !enabled { buffer = nil }
    }
    func store(_ new: CVPixelBuffer) { lock.lock(); defer { lock.unlock() }; if enabled { buffer = new } }
    func take() -> CVPixelBuffer? { lock.lock(); defer { lock.unlock() }; return buffer }
}

@available(iOS 27.0, *)
@MainActor final class ScreenCaptureService: NSObject, ScreenSource {
    var onStopped: (() -> Void)?
    private var stream: SCStream?
    private var receiver: Receiver?
    private var waiting: CheckedContinuation<SCContentFilter?, Never>?
    private var starting = false
    private var stopping: Task<Void, Never>?
    private let queue = DispatchQueue(label: "jp.folog.screen")

    var isAvailable: Bool { SCContentSharingPicker.shared.isAvailable }

    func start() async -> Bool {
        guard !starting, receiver == nil, isAvailable else { return stream != nil }
        starting = true
        defer { starting = false }
        let pendingStop = stopping
        let receiver = Receiver { [weak self] id, event in
            Task { @MainActor in self?.receive(event, from: id) }
        }
        self.receiver = receiver
        await pendingStop?.value
        guard self.receiver === receiver else { return false }
        stopping = nil
        await ClipAudioSession.shared.prepareAmbient()
        guard self.receiver === receiver else { return false }
        let picker = SCContentSharingPicker.shared
        var configuration = SCContentSharingPickerConfiguration()
        configuration.showsMicrophoneControl = false
        picker.defaultConfiguration = configuration
        picker.add(receiver)
        picker.isActive = true
        let filter = await withCheckedContinuation { continuation in
            waiting = continuation
            picker.present(using: .display)
        }
        guard self.receiver === receiver else { return false }
        // Another app is only in view when the whole display is shared.
        guard let filter, filter.style == .display else { release(); return false }
        let settings = SCStreamConfiguration()
        let scale = CGFloat(CameraService.dimension) / max(1, max(filter.contentRect.width, filter.contentRect.height))
        settings.width = max(1, Int(filter.contentRect.width * scale))
        settings.height = max(1, Int(filter.contentRect.height * scale))
        settings.capturesAudio = false
        settings.excludesCurrentProcessAudio = true
        await ClipAudioSession.shared.prepareAmbient()
        guard self.receiver === receiver else { return false }
        let stream = SCStream(filter: filter, configuration: settings, delegate: receiver)
        do {
            try stream.addStreamOutput(receiver, type: .screen, sampleHandlerQueue: queue)
            try await stream.startCapture()
        } catch {
            if self.receiver === receiver { release() }
            return false
        }
        guard self.receiver === receiver else { try? await stream.stopCapture(); return false }
        self.stream = stream
        return true
    }

    func stop() {
        guard let stream else { release(); return }
        self.stream = nil
        release()
        stopping = Task { try? await stream.stopCapture() }
    }

    func setFrameDeliveryEnabled(_ enabled: Bool) {
        receiver?.latest.setEnabled(enabled)
    }

    func frame() async -> Data? {
        guard stream != nil, let buffer = receiver?.latest.take() else { return nil }
        return await Task.detached(priority: .utility) { Self.squareRGB(buffer) }.value
    }

    private func receive(_ event: Receiver.Event, from id: UUID) {
        guard receiver?.id == id else { return }
        switch event {
        case .picked(let filter):
            guard let waiting else { return }
            self.waiting = nil
            waiting.resume(returning: filter)
        case .stopped:
            let wasRunning = stream != nil
            stream = nil
            release()
            if wasRunning { onStopped?() }
        }
    }

    private func release() {
        guard let receiver else { return }
        self.receiver = nil
        receiver.latest.setEnabled(false)
        let picker = SCContentSharingPicker.shared
        picker.remove(receiver)
        picker.isActive = false
        if let waiting { self.waiting = nil; waiting.resume(returning: nil) }
    }

    private static let softwareContext = CIContext(options: [.cacheIntermediates: false, .useSoftwareRenderer: true])

    // Fits the screen inside the square the model reads, on black.
    nonisolated private static func squareRGB(_ buffer: CVPixelBuffer) -> Data {
        RGBFrameConverter.squareRGB(from: buffer, center: true, context: softwareContext)
    }

    // Callbacks arrive off the main actor; this object only forwards them.
    private final class Receiver: NSObject, SCContentSharingPickerObserver, SCStreamDelegate, SCStreamOutput, @unchecked Sendable {
        enum Event: @unchecked Sendable { case picked(SCContentFilter?), stopped }
        let id = UUID()
        let latest = LatestFrame()
        private let send: (UUID, Event) -> Void
        init(send: @escaping (UUID, Event) -> Void) { self.send = send }

        func contentSharingPicker(_ picker: SCContentSharingPicker, didUpdateWith filter: SCContentFilter, for stream: SCStream?) { send(id, .picked(filter)) }
        func contentSharingPicker(_ picker: SCContentSharingPicker, didCancelFor stream: SCStream?) { send(id, .picked(nil)) }
        func contentSharingPickerStartDidFailWithError(_ error: any Error) { send(id, .picked(nil)) }
        func stream(_ stream: SCStream, didOutputSampleBuffer sampleBuffer: CMSampleBuffer, of type: SCStreamOutputType) {
            guard type == .screen, let buffer = sampleBuffer.imageBuffer else { return }
            latest.store(buffer)
        }
        func stream(_ stream: SCStream, didStopWithError error: any Error) { send(id, .stopped) }
    }
}
#endif
