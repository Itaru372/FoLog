import AVFoundation
import Accelerate
import ImageIO
import UIKit
import SwiftUI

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
    private let queue = DispatchQueue(label: "jp.folog.camera")
    private let lock = NSLock()
    private let aiContext = CIContext(options: [.cacheIntermediates: false])
    private var pending: CheckedContinuation<Data?, Never>?
    private var configured = false
    private var captureRotation = CameraRotation.upright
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
    @MainActor private func startAvailableCamera() async -> Bool {
        let granted = await AVCaptureDevice.requestAccess(for: .video)
        guard granted else { ClipDiagnostics.record("camera access denied"); return false }
        guard let device = self.device ?? AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back) else { return false }
        if rotation == nil {
            self.device = device
            let rotation = AVCaptureDevice.RotationCoordinator(device: device, previewLayer: nil)
            self.rotation = rotation
            rotationObservation = rotation.observe(\.videoRotationAngleForHorizonLevelCapture, options: [.initial, .new]) { [weak self] rotation, _ in
                let captureRotation = CameraRotation(nearestTo: rotation.videoRotationAngleForHorizonLevelCapture)
                guard let self else { return }
                self.queue.async { self.captureRotation = captureRotation }
            }
        }
        let deviceID = device.uniqueID
        return await withCheckedContinuation { continuation in
            queue.async {
                do {
                    if !self.configured {
                        guard let device = AVCaptureDevice(uniqueID: deviceID) else { continuation.resume(returning: false); return }
                        let input = try AVCaptureDeviceInput(device: device)
                        self.session.beginConfiguration()
                        self.session.sessionPreset = .medium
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
                        // Keep the capture pipeline stable; orient only the frames the writer and AI use.
                        if let connection = output.connection(with: .video), connection.isVideoRotationAngleSupported(0) {
                            connection.videoRotationAngle = 0
                        }
                        self.session.commitConfiguration(); self.configured = true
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
        autoreleasepool {
            let image = CIImage(cvPixelBuffer: buffer).oriented(captureRotation.imageOrientation)
            request.resume(returning: RGBFrameConverter.squareRGB(from: image, dimension: Self.dimension, context: aiContext))
        }
    }
}

enum RGBFrameConverter {
    private static let colorSpace = CGColorSpaceCreateDeviceRGB()

    static func squareRGB(from image: CIImage, dimension: Int, context: CIContext) -> Data {
        let extent = image.extent
        let scale = CGFloat(dimension) / max(1, max(extent.width, extent.height))
        let scaled = image.transformed(by: .init(scaleX: scale, y: scale))
        let rect = CGRect(x: 0, y: 0, width: dimension, height: dimension)
        let centered = scaled.transformed(by: .init(
            translationX: (CGFloat(dimension) - scaled.extent.width) / 2 - scaled.extent.minX,
            y: (CGFloat(dimension) - scaled.extent.height) / 2 - scaled.extent.minY
        ))
        let composed = centered.composited(over: CIImage(color: .black).cropped(to: rect))
        var rgba = [UInt8](repeating: 0, count: dimension * dimension * 4)
        context.render(composed, toBitmap: &rgba, rowBytes: dimension * 4, bounds: rect, format: .RGBA8, colorSpace: colorSpace)
        var rgb = Data(count: dimension * dimension * 3)
        rgba.withUnsafeMutableBytes { srcRaw in
            rgb.withUnsafeMutableBytes { dstRaw in
                guard let srcBase = srcRaw.baseAddress, let dstBase = dstRaw.baseAddress else { return }
                var src = vImage_Buffer(data: srcBase, height: vImagePixelCount(dimension), width: vImagePixelCount(dimension), rowBytes: dimension * 4)
                var dst = vImage_Buffer(data: dstBase, height: vImagePixelCount(dimension), width: vImagePixelCount(dimension), rowBytes: dimension * 3)
                vImageConvert_RGBA8888toRGB888(&src, &dst, vImage_Flags(kvImageNoFlags))
            }
        }
        _ = rgba.withUnsafeMutableBytes { $0.initializeMemory(as: UInt8.self, repeating: 0) }
        return rgb
    }
}

struct CameraPreview: UIViewRepresentable {
    let camera: CameraService
    func makeUIView(context: Context) -> PreviewView {
        let view = PreviewView()
        view.preview.session = camera.session
        view.preview.videoGravity = .resizeAspectFill
        if let device = camera.device { view.trackRotation(of: device) }
        return view
    }
    func updateUIView(_ uiView: PreviewView, context: Context) {}
}
final class PreviewView: UIView {
    override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }
    var preview: AVCaptureVideoPreviewLayer { layer as! AVCaptureVideoPreviewLayer }
    private var rotation: AVCaptureDevice.RotationCoordinator?
    private var observation: NSKeyValueObservation?

    func trackRotation(of device: AVCaptureDevice) {
        let rotation = AVCaptureDevice.RotationCoordinator(device: device, previewLayer: preview)
        self.rotation = rotation
        observation = rotation.observe(\.videoRotationAngleForHorizonLevelPreview, options: [.new]) { [weak self] _, _ in
            // AVFoundation delivers preview-angle changes on the main queue.
            MainActor.assumeIsolated { self?.applyRotation() }
        }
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
