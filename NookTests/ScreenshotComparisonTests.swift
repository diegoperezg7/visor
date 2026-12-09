import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers
import XCTest
@testable import Nook

final class ScreenshotComparisonTests: XCTestCase {
    private var folder: URL!

    override func setUpWithError() throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
    }

    override func tearDownWithError() throws {
        try FileManager.default.removeItem(at: folder)
    }

    func testComposesDifferentSizesInOrderWithoutMetadataOrOverwriting() throws {
        let before = try fixture("before.png", width: 400, height: 300, red: 1, blue: 0)
        let after = try fixture("after.png", width: 200, height: 350, red: 0, blue: 1)
        let beforeOriginal = try Data(contentsOf: before)
        let afterOriginal = try Data(contentsOf: after)
        let png = try ScreenshotComparison.png(before: before, after: after, beforeLabel: "Before", afterLabel: "After")
        let source = try XCTUnwrap(CGImageSourceCreateWithData(png as CFData, nil))
        let image = try XCTUnwrap(CGImageSourceCreateImageAtIndex(source, 0, nil))
        XCTAssertEqual(image.width, 872)
        XCTAssertEqual(image.height, 444)
        let lhs = try pixel(image, x: 224, y: 200)
        let rhs = try pixel(image, x: 648, y: 200)
        XCTAssertGreaterThan(lhs[0], 240)
        XCTAssertLessThan(lhs[2], 15)
        XCTAssertGreaterThan(rhs[2], 240)
        XCTAssertLessThan(rhs[0], 15)
        let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]
        XCTAssertNil(props?[kCGImagePropertyIPTCDictionary])
        XCTAssertNil(props?[kCGImagePropertyGPSDictionary])
        XCTAssertNil((props?[kCGImagePropertyPNGDictionary] as? [CFString: Any])?[kCGImagePropertyPNGDescription])
        let target = folder.appendingPathComponent("evidence.png")
        try ScreenshotComparison.save(png, to: target)
        XCTAssertEqual(try Data(contentsOf: target), png)
        XCTAssertThrowsError(try ScreenshotComparison.save(png, to: target))
        XCTAssertThrowsError(try ScreenshotComparison.save(png, to: before))
        XCTAssertEqual(try Data(contentsOf: before), beforeOriginal)
        XCTAssertEqual(try Data(contentsOf: after), afterOriginal)
    }

    func testBoundsLargeInputsAndRejectsUnreadableOrDuplicateSources() throws {
        let valid = try fixture("valid.png", width: 2400, height: 1200, red: 1, blue: 0)
        let alsoValid = try fixture("small.png", width: 240, height: 120, red: 0, blue: 1)
        let png = try ScreenshotComparison.png(before: valid, after: alsoValid, beforeLabel: "Antes", afterLabel: "Después")
        let source = try XCTUnwrap(CGImageSourceCreateWithData(png as CFData, nil))
        let image = try XCTUnwrap(CGImageSourceCreateImageAtIndex(source, 0, nil))
        XCTAssertEqual(image.width, 3672)
        XCTAssertEqual(image.height, 994)
        let unreadable = folder.appendingPathComponent("bad.png")
        try Data([0, 0, 0]).write(to: unreadable)
        XCTAssertThrowsError(try ScreenshotComparison.png(before: valid, after: unreadable, beforeLabel: "Antes", afterLabel: "Después"))
        XCTAssertThrowsError(try ScreenshotComparison.png(before: valid, after: valid, beforeLabel: "Antes", afterLabel: "Después"))
    }

    private func fixture(_ name: String, width: Int, height: Int, red: CGFloat, blue: CGFloat) throws -> URL {
        let space = try XCTUnwrap(CGColorSpace(name: CGColorSpace.sRGB))
        let context = try XCTUnwrap(CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                                             bytesPerRow: 0, space: space, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
        context.setFillColor(red: red, green: 0, blue: blue, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        let url = folder.appendingPathComponent(name)
        let destination = try XCTUnwrap(CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil))
        let image = try XCTUnwrap(context.makeImage())
        CGImageDestinationAddImage(destination, image, [kCGImagePropertyPNGDictionary: [kCGImagePropertyPNGDescription: "Synthetic fixture"]] as CFDictionary)
        XCTAssertTrue(CGImageDestinationFinalize(destination))
        return url
    }

    private func pixel(_ image: CGImage, x: Int, y: Int) throws -> [UInt8] {
        let cropped = try XCTUnwrap(image.cropping(to: CGRect(x: x, y: y, width: 1, height: 1)))
        let space = try XCTUnwrap(CGColorSpace(name: CGColorSpace.sRGB))
        var bytes = [UInt8](repeating: 0, count: 4)
        try bytes.withUnsafeMutableBytes { raw in
            let context = try XCTUnwrap(CGContext(data: raw.baseAddress, width: 1, height: 1, bitsPerComponent: 8,
                                                 bytesPerRow: 4, space: space,
                                                 bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue))
            context.draw(cropped, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        }
        return bytes
    }
}
