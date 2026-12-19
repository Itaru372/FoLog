import Accelerate
import CoreImage
import Foundation
import ImageIO

enum RGBFrameConverter {
    /// Converts a pixel buffer into a square RGB888 buffer over black without keeping intermediate RGBA bytes.
    nonisolated static func squareRGB(
        from buffer: CVPixelBuffer,
        dimension: Int = CameraService.dimension,
        orientation: CGImagePropertyOrientation? = nil,
        center: Bool,
        context: CIContext
    ) -> Data {
        autoreleasepool {
            let base = CIImage(cvPixelBuffer: buffer)
            let image = orientation.map { base.oriented($0) } ?? base
            let scale = CGFloat(dimension) / max(1, max(image.extent.width, image.extent.height))
            let scaled = image.transformed(by: .init(scaleX: scale, y: scale))
            let rect = CGRect(x: 0, y: 0, width: dimension, height: dimension)
            let fitted: CIImage = if center {
                scaled.transformed(by: .init(
                    translationX: (CGFloat(dimension) - scaled.extent.width) / 2 - scaled.extent.minX,
                    y: (CGFloat(dimension) - scaled.extent.height) / 2 - scaled.extent.minY
                ))
            } else {
                scaled
            }
            let composed = fitted.composited(over: CIImage(color: .black).cropped(to: rect))
            var rgba = [UInt8](repeating: 0, count: dimension * dimension * 4)
            context.render(
                composed,
                toBitmap: &rgba,
                rowBytes: dimension * 4,
                bounds: rect,
                format: .RGBA8,
                colorSpace: CGColorSpaceCreateDeviceRGB()
            )
            var rgb = Data(count: dimension * dimension * 3)
            rgba.withUnsafeMutableBytes { srcRaw in
                rgb.withUnsafeMutableBytes { dstRaw in
                    guard let srcBase = srcRaw.baseAddress, let dstBase = dstRaw.baseAddress else { return }
                    var src = vImage_Buffer(
                        data: srcBase,
                        height: vImagePixelCount(dimension),
                        width: vImagePixelCount(dimension),
                        rowBytes: dimension * 4
                    )
                    var dst = vImage_Buffer(
                        data: dstBase,
                        height: vImagePixelCount(dimension),
                        width: vImagePixelCount(dimension),
                        rowBytes: dimension * 3
                    )
                    vImageConvert_RGBA8888toRGB888(&src, &dst, vImage_Flags(kvImageNoFlags))
                }
            }
            _ = rgba.withUnsafeMutableBytes { $0.initializeMemory(as: UInt8.self, repeating: 0) }
            return rgb
        }
    }
}
