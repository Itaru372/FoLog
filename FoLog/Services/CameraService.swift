import AVFoundation
import ImageIO
import UIKit
import SwiftUI

enum CameraFacing: String, CaseIterable, Sendable {
    case back, front

    static let storageKey = "preferredCameraFacing"

    var avPosition: AVCaptureDevice.Position {
        switch self {
        case .back: .back
        case .front: .front
        }
    }

    var toggled: CameraFacing {
        self == .back ? .front : .back
    }

    static func load(from defaults: UserDefaults = .standard) -> CameraFacing {
        defaults.string(forKey: storageKey).flatMap(Self.init(rawValue:)) ?? .back
    }

    func save(to defaults: UserDefaults = .standard) {
        defaults.set(rawValue, forKey: Self.storageKey)
    }
}

enum CameraRotation: Int {
    case upright = 0, clockwise = 90, upsideDown = 180, counterclockwise = 270

    init(nearestTo angle: CGFloat) {
        let quarterTurns = Int((angle / 90).rounded()) % 4
        self = Self(rawValue: (quarterTurns + 4) % 4 * 90) ?? .upright
    }
    var imageOrientation: CGImagePropertyOrientation {
        switch self { case .upright: .up; case .clockwise: .right; case .upsideDown: .down; case .counterclockwise: .left }
    }
}

final class CameraService: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate, @unchecked Sendable {
    let session = AVCaptureSession()
    private let defaults: UserDefaults
    private let queue = DispatchQueue(label: "jp.folog.camera")
    private let lock = NSLock()
    private let aiContext = CIContext(options: [.cacheIntermediates: false])
    private var pending: CheckedContinuation<Data?, Never>?
    private var configured = false
    private var currentInput: AVCaptureDeviceInput?
    private var videoOutput: AVCaptureVideoDataOutput?
    private var captureRotation = CameraRotation.upright
    @MainActor private(set) var facing: CameraFacing
    @MainActor private(set) var device: AVCaptureDevice?
    @MainActor private var rotation: AVCaptureDevice.RotationCoordinator?
    @MainActor private var rotationObservation: NSKeyValueObservation?
    private var recording: TimelapseWriter?
    private var recordingSessionID: UUID?
    private var recordedSegments: [RecordedClip] = []
    private var recordingError: Error?
    private var failedRecording = false
    var recordingFailed: Bool { lock.lock(); defer { lock.unlock() }; return failedRecording }
    static let dimension = 512

    @MainActor static var canSwitchCamera: Bool {
        AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back) != nil
            && AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .front) != nil
    }

    @MainActor var canSwitchCamera: Bool { Self.canSwitchCamera }

    @MainActor init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        self.facing = CameraFacing.load(from: defaults)
        super.init()
        session.automaticallyConfiguresApplicationAudioSession = false
        session.configuresApplicationAudioSessionToMixWithOthers = true
    }
    func beginRecording(id: UUID) async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            queue.async {
                do {
                    guard self.recording == nil, self.recordingSessionID == nil else { throw ClipError.write }
                    self.recording = try TimelapseWriter(id: id)
                    self.recordingSessionID = id
                    self.recordedSegments = []
                    self.recordingError = nil
                    self.lock.lock(); self.failedRecording = false; self.lock.unlock()
                    continuation.resume()
                } catch {
                    ClipDiagnostics.record("camera begin recording failed error=\(ClipDiagnostics.errorCode(error))")
                    continuation.resume(throwing: error)
                }
            }
        }
    }
    // A video encoder may be interrupted while the app is suspended. Finish the
    // current segment before suspension and start a fresh writer on resumption.
    func sealRecordingSegment() async {
        await withCheckedContinuation { continuation in
            queue.async {
                let recording = self.recording; self.recording = nil
                guard let recording else {
                    continuation.resume(); return
                }
                recording.finish { result in
                    self.queue.async {
                        switch result {
                        case .success(let clip):
                            if let clip { self.recordedSegments.append(clip) }
                        case .failure(let error):
                            self.recordingError = self.recordingError ?? error
                            self.lock.lock(); self.failedRecording = true; self.lock.unlock()
                        }
                        continuation.resume()
                    }
                }
            }
        }
    }
    func finishRecording() async throws -> RecordedClip? {
        await sealRecordingSegment()
        let result: ([RecordedClip], Error?) = await withCheckedContinuation { continuation in
            queue.async {
                let result = (self.recordedSegments, self.recordingError)
                self.recordedSegments = []; self.recordingError = nil; self.recordingSessionID = nil
                continuation.resume(returning: result)
            }
        }
        if let error = result.1 { throw error }
        return try await ClipSegmentJoiner.join(result.0)
    }
    @MainActor func start() async -> Bool {
        #if targetEnvironment(simulator)
        return false
        #else
        return await startAvailableCamera()
        #endif
    }
    @MainActor private static func captureDevice(for preferred: CameraFacing) -> (device: AVCaptureDevice, facing: CameraFacing)? {
        if let device = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: preferred.avPosition) {
            return (device, preferred)
        }
        let fallback = preferred.toggled
        if let device = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: fallback.avPosition) {
            return (device, fallback)
        }
        if let device = AVCaptureDevice.default(for: .video) {
            return (device, device.position == .front ? .front : .back)
        }
        return nil
    }

    @MainActor private func bindRotation(for device: AVCaptureDevice) -> CameraRotation {
        if self.device?.uniqueID == device.uniqueID, let rotation {
            return CameraRotation(nearestTo: rotation.videoRotationAngleForHorizonLevelCapture)
        }
        rotationObservation?.invalidate()
        self.device = device
        let rotation = AVCaptureDevice.RotationCoordinator(device: device, previewLayer: nil)
        self.rotation = rotation
        let initial = CameraRotation(nearestTo: rotation.videoRotationAngleForHorizonLevelCapture)
        rotationObservation = rotation.observe(\.videoRotationAngleForHorizonLevelCapture, options: [.initial, .new]) { [weak self] rotation, _ in
            let captureRotation = CameraRotation(nearestTo: rotation.videoRotationAngleForHorizonLevelCapture)
            guard let self else { return }
            self.queue.async { self.captureRotation = captureRotation }
        }
        return initial
    }

    @MainActor private func startAvailableCamera() async -> Bool {
        let granted = await AVCaptureDevice.requestAccess(for: .video)
        guard granted else { ClipDiagnostics.record("camera access denied"); return false }
        let preferred = CameraFacing.load(from: defaults)
        guard let chosen = Self.captureDevice(for: preferred) else { return false }
        let initialRotation = bindRotation(for: chosen.device)
        facing = chosen.facing
        let deviceID = chosen.device.uniqueID
        await ClipAudioSession.shared.prepareAmbient()
        return await withCheckedContinuation { continuation in
            queue.async {
                do {
                    self.captureRotation = initialRotation
                    if !self.configured {
                        guard let device = AVCaptureDevice(uniqueID: deviceID) else { continuation.resume(returning: false); return }
                        let input = try AVCaptureDeviceInput(device: device)
                        self.session.beginConfiguration()
                        self.session.automaticallyConfiguresApplicationAudioSession = false
                        self.session.configuresApplicationAudioSessionToMixWithOthers = true
                        if self.session.isMultitaskingCameraAccessSupported {
                            self.session.isMultitaskingCameraAccessEnabled = true
                        }
                        guard self.session.canAddInput(input) else { self.session.commitConfiguration(); continuation.resume(returning: false); return }
                        self.session.addInput(input)
                        let output = AVCaptureVideoDataOutput()
                        output.alwaysDiscardsLateVideoFrames = true
                        output.videoSettings = [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA]
                        output.setSampleBufferDelegate(self, queue: self.queue)
                        guard self.session.canAddOutput(output) else {
                            self.session.removeInput(input)
                            self.session.commitConfiguration(); continuation.resume(returning: false); return
                        }
                        self.session.addOutput(output)
                        self.applyPreferredSessionPreset()
                        // Keep the capture pipeline stable; orient only the frames the writer and AI use.
                        if let connection = output.connection(with: .video), connection.isVideoRotationAngleSupported(0) {
                            connection.videoRotationAngle = 0
                        }
                        self.session.commitConfiguration()
                        self.currentInput = input
                        self.videoOutput = output
                        self.configured = true
                    } else if self.currentInput?.device.uniqueID != deviceID {
                        guard let device = AVCaptureDevice(uniqueID: deviceID) else { continuation.resume(returning: false); return }
                        try self.replaceInput(with: device)
                    }
                    self.session.startRunning()
                    if self.session.isRunning, self.recording == nil, self.recordingSessionID != nil {
                        do { self.recording = try TimelapseWriter(id: UUID()) }
                        catch {
                            self.recordingError = self.recordingError ?? error
                            self.lock.lock(); self.failedRecording = true; self.lock.unlock()
                            ClipDiagnostics.record("camera new segment failed error=\(ClipDiagnostics.errorCode(error))")
                        }
                    }
                    ClipDiagnostics.record("camera start running=\(self.session.isRunning) writerPresent=\(self.recording != nil)")
                    if self.session.isRunning { self.recording?.resume() }
                    continuation.resume(returning: self.session.isRunning)
                } catch {
                    ClipDiagnostics.record("camera start failed error=\(ClipDiagnostics.errorCode(error))")
                    continuation.resume(returning: false)
                }
            }
        }
    }

    @MainActor func switchCamera() async -> CameraFacing? {
        #if targetEnvironment(simulator)
        return nil
        #else
        let target = facing.toggled
        guard let nextDevice = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: target.avPosition) else {
            return nil
        }
        let nextID = nextDevice.uniqueID
        let switched = await withCheckedContinuation { continuation in
            queue.async {
                guard self.configured, let device = AVCaptureDevice(uniqueID: nextID) else {
                    continuation.resume(returning: false); return
                }
                do {
                    try self.replaceInput(with: device)
                    continuation.resume(returning: true)
                } catch {
                    ClipDiagnostics.record("camera switch failed error=\(ClipDiagnostics.errorCode(error))")
                    continuation.resume(returning: false)
                }
            }
        }
        guard switched else { return nil }
        let angle = bindRotation(for: nextDevice)
        queue.async { self.captureRotation = angle }
        facing = target
        target.save(to: defaults)
        return target
        #endif
    }

    static let preferredSessionPresets: [AVCaptureSession.Preset] = [.hd1920x1080, .hd1280x720, .medium]

    static func preferredSessionPreset(supported: (AVCaptureSession.Preset) -> Bool) -> AVCaptureSession.Preset? {
        preferredSessionPresets.first(where: supported)
    }

    // Must run on `queue` inside session beginConfiguration()/commitConfiguration().
    private func applyPreferredSessionPreset() {
        if let preset = Self.preferredSessionPreset(supported: { session.canSetSessionPreset($0) }) {
            session.sessionPreset = preset
        }
    }

    // Must run on `queue`. Swaps the active camera input without stopping recording and keeps raw capture unrotated.
    private func replaceInput(with device: AVCaptureDevice) throws {
        guard currentInput?.device.uniqueID != device.uniqueID else { return }
        let newInput = try AVCaptureDeviceInput(device: device)
        let previousInput = currentInput
        session.beginConfiguration()
        if let previousInput { session.removeInput(previousInput) }
        var canAdd = session.canAddInput(newInput)
        if !canAdd && session.canSetSessionPreset(.medium) {
            session.sessionPreset = .medium
            canAdd = session.canAddInput(newInput)
        }
        if canAdd {
            session.addInput(newInput)
            currentInput = newInput
            applyPreferredSessionPreset()
            if let connection = videoOutput?.connection(with: .video), connection.isVideoRotationAngleSupported(0) {
                connection.videoRotationAngle = 0
            }
            session.commitConfiguration()
        } else {
            if let previousInput, session.canAddInput(previousInput) {
                session.addInput(previousInput)
                applyPreferredSessionPreset()
            }
            session.commitConfiguration()
            throw ClipError.write
        }
    }
    func stop() {
        lock.lock(); let request = pending; pending = nil; lock.unlock()
        request?.resume(returning: nil)
        queue.async {
            ClipDiagnostics.record("camera stopping running=\(self.session.isRunning) writerPresent=\(self.recording != nil)")
            self.recording?.pause()
            if self.session.isRunning { self.session.stopRunning() }
        }
    }
    func frame() async -> Data? {
        await withCheckedContinuation { request in
            lock.lock(); let old = pending; pending = request; lock.unlock()
            old?.resume(returning: nil)
            queue.asyncAfter(deadline: .now() + 3) {
                self.lock.lock(); let timedOut = self.pending; self.pending = nil; self.lock.unlock()
                timedOut?.resume(returning: nil)
            }
        }
    }
    func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer, from connection: AVCaptureConnection) {
        guard let buffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { return }
        recording?.append(buffer, orientation: captureRotation.imageOrientation)
        if recording?.failure != nil { lock.lock(); failedRecording = true; lock.unlock() }
        lock.lock(); let request = pending; pending = nil; lock.unlock()
        guard let request else { return }
        // AI input stays in memory; the separate writer owns the user-requested clip.
        let rgb = RGBFrameConverter.squareRGB(
            from: buffer,
            orientation: captureRotation.imageOrientation,
            center: false,
            context: aiContext
        )
        request.resume(returning: rgb)
    }
}

struct CameraPreview: UIViewRepresentable {
    let camera: CameraService
    var deviceID: String? = nil
    func makeUIView(context: Context) -> PreviewView {
        let view = PreviewView()
        view.preview.session = camera.session
        view.preview.videoGravity = .resizeAspectFill
        if let device = camera.device { view.trackRotationIfNeeded(of: device) }
        return view
    }
    func updateUIView(_ uiView: PreviewView, context: Context) {
        _ = deviceID
        if let device = camera.device { uiView.trackRotationIfNeeded(of: device) }
    }
}
final class PreviewView: UIView {
    override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }
    var preview: AVCaptureVideoPreviewLayer { layer as! AVCaptureVideoPreviewLayer }
    private var trackedDeviceID: String?
    private var rotation: AVCaptureDevice.RotationCoordinator?
    private var observation: NSKeyValueObservation?

    func trackRotationIfNeeded(of device: AVCaptureDevice) {
        guard trackedDeviceID != device.uniqueID else {
            applyRotation()
            return
        }
        trackedDeviceID = device.uniqueID
        observation?.invalidate()
        let rotation = AVCaptureDevice.RotationCoordinator(device: device, previewLayer: preview)
        self.rotation = rotation
        observation = rotation.observe(\.videoRotationAngleForHorizonLevelPreview, options: [.initial, .new]) { [weak self] _, _ in
            // AVFoundation delivers preview-angle changes on the main queue.
            MainActor.assumeIsolated { self?.applyRotation() }
        }
        applyRotation()
    }
    override func didMoveToWindow() {
        super.didMoveToWindow()
        applyRotation()
    }
    override func layoutSubviews() {
        super.layoutSubviews()
        applyRotation()
    }
    private func applyRotation() {
        guard window != nil, let rotation, let connection = preview.connection else { return }
        let angle = CGFloat(CameraRotation(nearestTo: rotation.videoRotationAngleForHorizonLevelPreview).rawValue)
        guard connection.videoRotationAngle != angle, connection.isVideoRotationAngleSupported(angle) else { return }
        connection.videoRotationAngle = angle
    }
}

// A small, memory-only luminance signature of the desk region. Never written to disk.
struct MotionSignature {
    private var values: [Double]
    let usable: Bool
    init(rgb: Data, dimension: Int = CameraService.dimension) {
        var cells: [Double] = []
        guard dimension >= 32, rgb.count == dimension * dimension * 3 else {
            values = []; usable = false; return
        }
        rgb.withUnsafeBytes { raw in
            let bytes = raw.bindMemory(to: UInt8.self)
            for row in 0..<32 {
                for column in 0..<32 {
                    let y = Int((0.1 + Double(row) / 31 * 0.8) * Double(dimension - 1))
                    let x = Int((0.1 + Double(column) / 31 * 0.6) * Double(dimension - 1))
                    let i = (y * dimension + x) * 3
                    cells.append((Double(bytes[i]) * 0.299 + Double(bytes[i + 1]) * 0.587 + Double(bytes[i + 2]) * 0.114) / 255)
                }
            }
        }
        let mean = cells.reduce(0, +) / Double(cells.count)
        let variance = cells.reduce(0) { $0 + ($1 - mean) * ($1 - mean) } / Double(cells.count)
        usable = mean > 0.04 && mean < 0.96 && variance > 0.002
        values = cells.map { $0 - mean }
    }
    func difference(from previous: MotionSignature) -> Double? {
        guard usable, previous.usable, values.count == previous.values.count, !values.isEmpty else { return nil }
        return zip(values, previous.values).reduce(0) { $0 + abs($1.0 - $1.1) } / Double(values.count)
    }
    mutating func clear() { for index in values.indices { values[index] = 0 }; values.removeAll() }
}
