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

import SwiftUI

extension MenuBarSpaceBehaviorTests {
    @MainActor func testMixerSurfaceRestoresSystemWindowColorAndOpacity() throws {
        for dark in [true, false] {
            let appearance = try XCTUnwrap(NSAppearance(named: dark ? .darkAqua : .aqua))
            let rect = NSRect(x: 0, y: 0, width: 128, height: 72)
            let window = NSWindow(contentRect: rect, styleMask: [.borderless], backing: .buffered, defer: false)
            window.appearance = appearance
            window.isOpaque = false
            window.backgroundColor = .clear
            let root = Color.clear.frame(width: 128, height: 72)
                .nativeMenuBarPopoverSurface(opaque: true).environment(\.colorScheme, dark ? .dark : .light)
            let host = NSHostingView(rootView: root)
            window.contentView = host
            window.setContentSize(rect.size)
            host.layoutSubtreeIfNeeded()
            let image = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: rect))
            host.cacheDisplay(in: rect, to: image)
            let actual = try XCTUnwrap(image.colorAt(x: image.pixelsWide / 2, y: image.pixelsHigh / 2))
            XCTAssertGreaterThan(actual.alphaComponent, 0.995)
            var expected: NSColor?
            appearance.performAsCurrentDrawingAppearance {
                expected = NSColor.windowBackgroundColor.usingColorSpace(.deviceRGB)
            }
            let color = try XCTUnwrap(expected)
            let actualRGB = try XCTUnwrap(actual.usingColorSpace(.deviceRGB))
            XCTAssertEqual(actualRGB.redComponent, color.redComponent, accuracy: 0.07)
            XCTAssertEqual(actualRGB.greenComponent, color.greenComponent, accuracy: 0.07)
            XCTAssertEqual(actualRGB.blueComponent, color.blueComponent, accuracy: 0.07)
        }
    }
}
