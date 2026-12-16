import AppKit
import XCTest

final class MenuBarSpaceBehaviorTests: XCTestCase {
    @MainActor
    func testStatusPopoverUsesCompatibleFullScreenSpaceFlags() {
        let behavior = MenuBarController.panelCollectionBehavior(
            from: [.primary, .fullScreenNone, .moveToActiveSpace, .ignoresCycle]
        )
        XCTAssertTrue(behavior.contains([.canJoinAllApplications, .canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]))
        XCTAssertTrue(behavior.intersection([.primary, .auxiliary, .fullScreenNone, .fullScreenPrimary, .moveToActiveSpace]).isEmpty)
    }

    @MainActor
    func testRealPanelIsAnInteractiveNonactivatingMenuLevelWindow() {
        let panel = SoundpaneStatusPanel()
        XCTAssertEqual(panel.level, .popUpMenu)
        XCTAssertTrue(panel.styleMask.contains(.nonactivatingPanel))
        XCTAssertTrue(panel.collectionBehavior.contains([.fullScreenAuxiliary, .canJoinAllApplications]))
        XCTAssertTrue(panel.canBecomeKey)
        XCTAssertFalse(panel.canBecomeMain)
        XCTAssertFalse(panel.ignoresMouseEvents)
        XCTAssertFalse(panel.hidesOnDeactivate)
        XCTAssertFalse(panel.isVisible)
    }

    @MainActor
    func testPanelFrameClampsToActiveDisplayIncludingNegativeCoordinates() {
        let screen = NSRect(x: -1000, y: -100, width: 1000, height: 900)
        let menu = NSRect(x: -100, y: 782, width: 30, height: 20)
        let frame = MenuBarController.panelFrame(size: NSSize(width: 400, height: 540),
                                                  buttonFrame: menu, topY: 780, screen: screen)
        XCTAssertEqual(frame, NSRect(x: -408, y: 240, width: 400, height: 540))
        XCTAssertTrue(screen.contains(frame))
    }
}
