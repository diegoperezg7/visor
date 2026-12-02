import XCTest
@testable import Nook

/// En que seccion se abre el panel y que hace Escape.
@MainActor
final class NotchViewModelTests: XCTestCase {
    private func makeModel() -> NotchViewModel {
        NotchViewModel(metrics: NotchMetrics(hasNotch: true, screenFrame: CGRect(x: 0, y: 0, width: 1470, height: 956), notchWidth: 190, notchHeight: 32))
    }

    func testHoverOpensWhereThePanelWasLast() {
        XCTAssertEqual(NotchViewModel.hoverTab(dragging: false, resume: nil, live: nil, last: .screenshots, notice: .mail), .screenshots)
        // Sin ninguna anterior (recien abierta la app), la del aviso.
        XCTAssertEqual(NotchViewModel.hoverTab(dragging: false, resume: nil, live: nil, last: nil, notice: .agents), .agents)
        XCTAssertNil(NotchViewModel.hoverTab(dragging: false, resume: nil, live: nil, last: nil, notice: nil))
    }

    func testLiveActivityStillWinsOverTheLastTab() {
        XCTAssertEqual(NotchViewModel.hoverTab(dragging: false, resume: nil, live: .music, last: .clipboard, notice: nil), .music)
        // Pero al volver tras arrastrar algo fuera, la seccion de la que salio.
        XCTAssertEqual(NotchViewModel.hoverTab(dragging: false, resume: .screenshots, live: .music, last: .clipboard, notice: nil), .screenshots)
    }

    func testDraggingAlwaysOpensTheShelf() {
        XCTAssertEqual(NotchViewModel.hoverTab(dragging: true, resume: .screenshots, live: .music, last: .clipboard, notice: .mail), .shelf)
    }

    func testEscapeClearsTheSelectionBeforeClosing() {
        let model = makeModel()
        let screenshots = ScreenshotLibrary(defaults: UserDefaults(suiteName: "NookTest-\(UUID().uuidString)")!)
        model.open(reason: .hover, tab: .clipboard)
        model.toggleSelection(UUID())
        model.escape(screenshots: screenshots)
        XCTAssertTrue(model.selection.isEmpty)
        XCTAssertTrue(model.isOpen)
        model.escape(screenshots: screenshots)
        XCTAssertFalse(model.isOpen)
    }

    func testEscapeInScreenshotsClearsTheirSelection() {
        let model = makeModel()
        let screenshots = ScreenshotLibrary(defaults: UserDefaults(suiteName: "NookTest-\(UUID().uuidString)")!)
        model.open(reason: .hover, tab: .screenshots)
        screenshots.selection = [URL(fileURLWithPath: "/tmp/a.png")]
        model.escape(screenshots: screenshots)
        XCTAssertTrue(screenshots.selection.isEmpty)
        XCTAssertTrue(model.isOpen)
        model.escape(screenshots: screenshots)
        XCTAssertFalse(model.isOpen)
    }

    func testSelectionIsClearedOnTabChangeAndClose() {
        let model = makeModel()
        model.open(reason: .hover, tab: .shelf)
        model.toggleSelection(UUID())
        model.tab = .clipboard
        XCTAssertTrue(model.selection.isEmpty)
        model.toggleSelection(UUID())
        model.close()
        XCTAssertTrue(model.selection.isEmpty)
    }

    func testClosingRemembersTheTabButNotLiveActivities() {
        let model = makeModel()
        model.open(reason: .hover, tab: .screenshots)
        model.close()
        XCTAssertEqual(model.lastTab, .screenshots)
        model.open(reason: .hover, tab: .music)
        model.close()
        XCTAssertEqual(model.lastTab, .screenshots)
    }
}
