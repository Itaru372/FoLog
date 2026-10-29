import AVFoundation
import UIKit
import SwiftUI

final class CameraService: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate, @unchecked Sendable {
    let session = AVCaptureSession()
    private let queue = DispatchQueue(label: "jp.folog.camera")
    private let lock = NSLock()
    private var pending: CheckedContinuation<Data?, Never>?
    private var configured = false
    private var recording: TimelapseWriter?
    private var recordingSessionID: UUID?
    private var recordedSegments: [RecordedClip] = []
    private var recordingError: Error?
    private var failedRecording = false
    var recordingFailed: Bool { lock.lock(); defer { lock.unlock() }; return failedRecording }
    static let dimension = 768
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
    func start() async -> Bool {
        #if targetEnvironment(simulator)
        return false
        #else
        let granted = await AVCaptureDevice.requestAccess(for: .video)
        guard granted else { ClipDiagnostics.record("camera access denied"); return false }
        return await withCheckedContinuation { continuation in
            queue.async {
                do {
                    if !self.configured {
                        guard let device = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back) else { continuation.resume(returning: false); return }
                        self.session.beginConfiguration()
                        self.session.sessionPreset = .medium
                        let input = try AVCaptureDeviceInput(device: device)
                        guard self.session.canAddInput(input) else { self.session.commitConfiguration(); continuation.resume(returning: false); return }
                        self.session.addInput(input)
                        let output = AVCaptureVideoDataOutput()
                        output.alwaysDiscardsLateVideoFrames = true
                        output.videoSettings = [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA]
                        output.setSampleBufferDelegate(self, queue: self.queue)
                        guard self.session.canAddOutput(output) else { self.session.commitConfiguration(); continuation.resume(returning: false); return }
                        self.session.addOutput(output)
                        if let connection = output.connection(with: .video), connection.isVideoRotationAngleSupported(90) { connection.videoRotationAngle = 90 }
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
        #endif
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
        recording?.append(buffer)
        if recording?.failure != nil { lock.lock(); failedRecording = true; lock.unlock() }
        lock.lock(); let request = pending; pending = nil; lock.unlock()
        guard let request else { return }
        // AI input stays in memory; the separate writer owns the user-requested clip.
        autoreleasepool {
            let image = CIImage(cvPixelBuffer: buffer)
            let extent = image.extent
            let scale = CGFloat(Self.dimension) / max(extent.width, extent.height)
            let scaled = image.transformed(by: .init(scaleX: scale, y: scale))
            let rect = CGRect(x: 0, y: 0, width: Self.dimension, height: Self.dimension)
            let composed = scaled.composited(over: CIImage(color: .black).cropped(to: rect))
            var rgba = [UInt8](repeating: 0, count: Self.dimension * Self.dimension * 4)
            CIContext(options: [.cacheIntermediates: false]).render(composed, toBitmap: &rgba, rowBytes: Self.dimension * 4, bounds: rect, format: .RGBA8, colorSpace: CGColorSpaceCreateDeviceRGB())
            var rgb = Data(count: Self.dimension * Self.dimension * 3)
            rgb.withUnsafeMutableBytes { bytes in
                let dst = bytes.bindMemory(to: UInt8.self)
                for i in 0..<(Self.dimension * Self.dimension) { dst[i*3] = rgba[i*4]; dst[i*3+1] = rgba[i*4+1]; dst[i*3+2] = rgba[i*4+2] }
            }
            _ = rgba.withUnsafeMutableBytes { $0.initializeMemory(as: UInt8.self, repeating: 0) }
            request.resume(returning: rgb)
        }
    }
}

struct CameraPreview: UIViewRepresentable {
    let session: AVCaptureSession
    func makeUIView(context: Context) -> PreviewView { let view = PreviewView(); view.preview.session = session; view.preview.videoGravity = .resizeAspectFill; return view }
    func updateUIView(_ uiView: PreviewView, context: Context) {}
}
final class PreviewView: UIView {
    override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }
    var preview: AVCaptureVideoPreviewLayer { layer as! AVCaptureVideoPreviewLayer }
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
