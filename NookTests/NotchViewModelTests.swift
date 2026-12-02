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

    func testShiftClickSelectsTheRangeFromTheLastMarked() {
        let ids = (0..<6).map { _ in UUID() }
        let model = makeModel()
        model.toggleSelection(ids[1])
        model.extendSelection(to: ids[4], in: ids)
        XCTAssertEqual(model.selection, Set(ids[1...4]))
        // Hacia atras, y sumando a lo que ya habia.
        model.toggleSelection(ids[5])
        model.extendSelection(to: ids[0], in: ids)
        XCTAssertEqual(model.selection, Set(ids))
    }

    func testShiftClickWithoutAnchorSelectsOnlyThatOne() {
        let ids = (0..<4).map { _ in UUID() }
        let model = makeModel()
        model.extendSelection(to: ids[2], in: ids)
        XCTAssertEqual(model.selection, [ids[2]])
        // Vaciar la seleccion olvida el ancla.
        model.selection = []
        model.extendSelection(to: ids[3], in: ids)
        XCTAssertEqual(model.selection, [ids[3]])
    }

    func testRangeIgnoresAnAnchorThatIsNoLongerVisible() {
        XCTAssertEqual(RangeSelection.extend([], anchor: "oculta", to: "b", in: ["a", "b", "c"]), ["b"])
        XCTAssertEqual(RangeSelection.extend(["x"], anchor: "c", to: "a", in: ["a", "b", "c"]), ["x", "a", "b", "c"])
    }

    func testCommandAAndCAreRecognized() throws {
        func key(_ characters: String, _ flags: NSEvent.ModifierFlags) throws -> NSEvent {
            try XCTUnwrap(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0, windowNumber: 0,
                                           context: nil, characters: characters, charactersIgnoringModifiers: characters,
                                           isARepeat: false, keyCode: 0))
        }
        XCTAssertEqual(NotchPanel.shortcut(for: try key("a", .command)), .selectAll)
        XCTAssertEqual(NotchPanel.shortcut(for: try key("c", .command)), .copy)
        XCTAssertNil(NotchPanel.shortcut(for: try key("c", [.command, .shift])))
        XCTAssertNil(NotchPanel.shortcut(for: try key("a", [])))
    }

    func testShortcutsOnlyApplyToSectionsWithCards() {
        let model = makeModel()
        XCTAssertFalse(model.shortcut(.selectAll), "cerrado")
        model.open(reason: .hotKey, tab: .clipboard)
        XCTAssertTrue(model.shortcut(.selectAll))
        XCTAssertTrue(model.shortcut(.copy))
        XCTAssertEqual(model.selectAllRequest, 1)
        XCTAssertEqual(model.copyRequest, 1)
        model.tab = .calendar
        XCTAssertFalse(model.shortcut(.selectAll))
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
