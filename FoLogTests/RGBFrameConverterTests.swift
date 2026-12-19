import CoreImage
import CoreVideo
import XCTest
@testable import FoLog

final class RGBFrameConverterTests: XCTestCase {
    private func makeBuffer(width: Int, height: Int, fill: (Int, Int) -> (UInt8, UInt8, UInt8)) throws -> CVPixelBuffer {
        var buffer: CVPixelBuffer?
        let status = CVPixelBufferCreate(
            kCFAllocatorDefault,
            width,
            height,
            kCVPixelFormatType_32BGRA,
            [kCVPixelBufferIOSurfacePropertiesKey as String: [:]] as CFDictionary,
            &buffer
        )
        XCTAssertEqual(status, kCVReturnSuccess)
        let unwrapped = try XCTUnwrap(buffer)
        CVPixelBufferLockBaseAddress(unwrapped, [])
        defer { CVPixelBufferUnlockBaseAddress(unwrapped, []) }
        let bytesPerRow = CVPixelBufferGetBytesPerRow(unwrapped)
        let base = try XCTUnwrap(CVPixelBufferGetBaseAddress(unwrapped)).assumingMemoryBound(to: UInt8.self)
        for y in 0..<height {
            for x in 0..<width {
                let (r, g, b) = fill(x, y)
                let offset = y * bytesPerRow + x * 4
                base[offset] = b
                base[offset + 1] = g
                base[offset + 2] = r
                base[offset + 3] = 255
            }
        }
        return unwrapped
    }

    private func pixel(in rgb: Data, dimension: Int, x: Int, y: Int) -> (UInt8, UInt8, UInt8) {
        let offset = (y * dimension + x) * 3
        return (rgb[offset], rgb[offset + 1], rgb[offset + 2])
    }

    func testSquareRGBCentersLandscapeFrameWithBlackLetterbox() throws {
        let buffer = try makeBuffer(width: 8, height: 4) { _, _ in (255, 128, 0) }
        let context = CIContext(options: [.cacheIntermediates: false, .useSoftwareRenderer: true])
        let rgb = RGBFrameConverter.squareRGB(from: buffer, dimension: 8, center: true, context: context)
        XCTAssertEqual(rgb.count, 8 * 8 * 3)

        // Top and bottom rows should be black bars; middle rows should hold the orange content.
        let top = pixel(in: rgb, dimension: 8, x: 4, y: 0)
        let middle = pixel(in: rgb, dimension: 8, x: 4, y: 4)
        let bottom = pixel(in: rgb, dimension: 8, x: 4, y: 7)
        XCTAssertLessThan(top.0, 10)
        XCTAssertGreaterThan(middle.0, 240)
        XCTAssertLessThan(bottom.0, 10)
    }

    func testSquareRGBNonCenteredMatchesExpectedByteCountAndPlacesFromOrigin() throws {
        let buffer = try makeBuffer(width: 8, height: 4) { _, _ in (0, 255, 0) }
        let context = CIContext(options: [.cacheIntermediates: false, .useSoftwareRenderer: true])
        let rgb = RGBFrameConverter.squareRGB(from: buffer, dimension: 8, center: false, context: context)
        XCTAssertEqual(rgb.count, 8 * 8 * 3)

        // Without centering, CIImage origin stays at (0,0) (bottom in CI coordinates = bottom rows in top-down bitmap).
        let top = pixel(in: rgb, dimension: 8, x: 4, y: 0)
        let bottom = pixel(in: rgb, dimension: 8, x: 4, y: 6)
        XCTAssertLessThan(top.1, 10)
        XCTAssertGreaterThan(bottom.1, 240)
    }

    func testSquareRGBAppliesOrientation() throws {
        // Left half red, right half blue in upright coordinates.
        let buffer = try makeBuffer(width: 8, height: 8) { x, _ in
            x < 4 ? (255, 0, 0) : (0, 0, 255)
        }
        let context = CIContext(options: [.cacheIntermediates: false, .useSoftwareRenderer: true])
        let upright = RGBFrameConverter.squareRGB(from: buffer, dimension: 8, orientation: .up, center: true, context: context)
        let rotated = RGBFrameConverter.squareRGB(from: buffer, dimension: 8, orientation: .right, center: true, context: context)

        XCTAssertNotEqual(upright, rotated)
        let rotatedTop = pixel(in: rotated, dimension: 8, x: 4, y: 1)
        let rotatedBottom = pixel(in: rotated, dimension: 8, x: 4, y: 6)
        XCTAssertGreaterThan(rotatedTop.0, 240)
        XCTAssertGreaterThan(rotatedBottom.2, 240)
    }
}
