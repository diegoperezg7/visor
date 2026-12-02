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
