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

    func testCachedThumbnailIsNilUntilGenerated() {
        XCTAssertNil(Thumbnails.cached(for: URL(fileURLWithPath: "/tmp/\(UUID().uuidString).png"), size: CGSize(width: 320, height: 200)))
    }
}
