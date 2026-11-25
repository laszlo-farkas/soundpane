import AppKit
import SwiftUI

@MainActor
enum AppModelHolder {
    private(set) static weak var model: SoundPaneModel?

    static func install(_ model: SoundPaneModel) {
        self.model = model
    }
}

@MainActor
final class SettingsWindowController: NSObject, NSWindowDelegate {
    static let shared = SettingsWindowController()

    private var window: NSWindow?

    var isVisible: Bool {
        window?.isVisible == true
    }

    func present() {
        guard let model = AppModelHolder.model else { return }

        if let window {
            centerOnMainScreen(window)
            bringToFront(window)
            return
        }

        let hosting = NSHostingController(rootView: SettingsPanel(model: model))
        hosting.sizingOptions = [.intrinsicContentSize]

        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 460, height: 500),
            styleMask: [.titled, .closable, .miniaturizable],
            backing: .buffered,
            defer: false
        )
        window.title = "SoundPane Settings"
        window.contentViewController = hosting
        window.isReleasedWhenClosed = false
        window.delegate = self
        self.window = window

        NSApp.setActivationPolicy(.regular)
        DispatchQueue.main.async {
            window.layoutIfNeeded()
            self.centerOnMainScreen(window)
            self.bringToFront(window)
        }
    }

    private func centerOnMainScreen(_ window: NSWindow) {
        let screen = window.screen ?? NSScreen.main
        guard let visible = screen?.visibleFrame else {
            window.center()
            return
        }
        let frame = window.frame
        let origin = NSPoint(
            x: visible.midX - frame.width / 2,
            y: visible.midY - frame.height / 2
        )
        window.setFrameOrigin(origin)
    }

    private func bringToFront(_ window: NSWindow) {
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }

    func windowWillClose(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
    }
}