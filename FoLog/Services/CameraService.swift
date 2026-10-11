import AVFoundation
import UIKit
import SwiftUI

final class CameraService: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate, @unchecked Sendable {
    let session = AVCaptureSession()
    private let queue = DispatchQueue(label: "jp.folog.camera")
    private let lock = NSLock()
    private var pending: CheckedContinuation<Data?, Never>?
    private var configured = false
    static let dimension = 768
    func start() async -> Bool {
        #if targetEnvironment(simulator)
        return false
        #else
        let granted = await AVCaptureDevice.requestAccess(for: .video)
        guard granted else { return false }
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
                    self.session.startRunning(); continuation.resume(returning: self.session.isRunning)
                } catch { continuation.resume(returning: false) }
            }
        }
        #endif
    }
    func stop() {
        lock.lock(); let request = pending; pending = nil; lock.unlock()
        request?.resume(returning: nil)
        queue.async { if self.session.isRunning { self.session.stopRunning() } }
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
        lock.lock(); let request = pending; pending = nil; lock.unlock()
        guard let request else { return }
        guard let buffer = CMSampleBufferGetImageBuffer(sampleBuffer) else { request.resume(returning: nil); return }
        // No JPEG, Photos, caches, temporary files, or network requests.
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
