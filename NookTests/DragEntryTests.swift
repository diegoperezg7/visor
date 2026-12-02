import AppKit
import XCTest
@testable import Nook

/// La imagen que se ve al arrastrar varias capturas.
@MainActor
final class DragEntryTests: XCTestCase {
    private let url = URL(fileURLWithPath: "/tmp/Captura de pantalla.png")

    func testThumbnailKeepsItsProportion() {
        let entry = DragEntry.file(url, preview: NSImage(size: CGSize(width: 320, height: 200)))
        XCTAssertEqual(entry.size, CGSize(width: 96, height: 60))
        XCTAssertEqual(entry.icon.size, CGSize(width: 320, height: 200))
        XCTAssertEqual((entry.writer as? NSURL) as URL?, url)
    }

    func testWithoutThumbnailFallsBackToTheIcon() {
        XCTAssertEqual(DragEntry.file(url, preview: nil).size, CGSize(width: 48, height: 48))
        XCTAssertEqual(DragEntry.file(url, preview: NSImage(size: .zero)).size, CGSize(width: 48, height: 48))
    }

    /// Una tarjeta ya vista arrastra su miniatura (apaisada, no el icono cuadrado).
    func testCardFileUsesTheCardThumbnailOnceGenerated() async throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).png")
        defer { try? FileManager.default.removeItem(at: url) }
        let rep = try XCTUnwrap(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 320, pixelsHigh: 160, bitsPerSample: 8,
                                                 samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                                                 bytesPerRow: 0, bitsPerPixel: 0))
        try XCTUnwrap(rep.representation(using: .png, properties: [:])).write(to: url)
        XCTAssertEqual(DragEntry.cardFile(url).size, CGSize(width: 48, height: 48))
        _ = await Thumbnails.image(for: url)
        let size = DragEntry.cardFile(url).size
        XCTAssertEqual(size.width, DragEntry.previewSide)
        XCTAssertLessThan(size.height, size.width)
    }

    func testCachedThumbnailIsNilUntilGenerated() {
        XCTAssertNil(Thumbnails.cached(for: URL(fileURLWithPath: "/tmp/\(UUID().uuidString).png"), size: CGSize(width: 320, height: 200)))
    }
}
