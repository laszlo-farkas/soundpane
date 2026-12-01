import AppKit
import SwiftUI
import os

/// Native `NSStatusItem` — left click toggles the panel; right click shows `NSMenu` (like Home Assistant).
@MainActor
final class MenuBarController: NSObject, NSPopoverDelegate {
    private let logger = Logger(subsystem: "com.laszlo-farkas.soundpane", category: "menu")
    /// Gap between menu bar bottom and the panel’s visible top edge.
    private static let panelGapBelowMenuBar: CGFloat = 2
    /// `NSPopover` keeps empty space for a hidden arrow — nudge the window up by this much.
    private static let hiddenPopoverArrowPadding: CGFloat = 11

    private let model: SoundpaneModel
    private let statusItem: NSStatusItem
    private let popover: NSPopover
    private let contextMenu: NSMenu
    private var globalMouseDownMonitor: Any?
    private var localMouseDownMonitor: Any?
    private var resignActiveObserver: NSObjectProtocol?
    private var closePopoverObserver: NSObjectProtocol?

    init(model: SoundpaneModel) {
        self.model = model
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        popover = NSPopover()
        contextMenu = NSMenu()
        super.init()
        configureMenu()
        configurePopover()
        configureStatusItem()
        resignActiveObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didResignActiveNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                guard !SettingsWindowController.shared.isVisible,
                      !UsageLicenseWindowController.shared.isWindowVisible else { return }
                self?.closePanelIfShown()
            }
        }
        closePopoverObserver = NotificationCenter.default.addObserver(
            forName: .soundpaneCloseMenuPopover,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.closePanelImmediately()
            }
        }
    }

    deinit {
        if let closePopoverObserver {
            NotificationCenter.default.removeObserver(closePopoverObserver)
        }
        if let resignActiveObserver {
            NotificationCenter.default.removeObserver(resignActiveObserver)
        }
        if let globalMouseDownMonitor {
            NSEvent.removeMonitor(globalMouseDownMonitor)
        }
        if let localMouseDownMonitor {
            NSEvent.removeMonitor(localMouseDownMonitor)
        }
    }

    private func configureStatusItem() {
        guard let button = statusItem.button else { return }
        let config = NSImage.SymbolConfiguration(pointSize: 13, weight: .medium)
        button.image = NSImage(
            systemSymbolName: "speaker.wave.2.fill",
            accessibilityDescription: "Soundpane"
        )?.withSymbolConfiguration(config)
        button.toolTip = "Soundpane"
        button.target = self
        button.action = #selector(handleStatusItemClick(_:))
        button.sendAction(on: [.leftMouseUp, .rightMouseUp])
    }

    private func configurePopover() {
        popover.behavior = .transient
        popover.animates = true
        popover.delegate = self
        // Arrow-free panel: status bar icons reorder; the anchor triangle misaligns.
        if popover.responds(to: Selector(("setShouldHideAnchor:"))) {
            popover.setValue(true, forKey: "shouldHideAnchor")
        }
        if popover.responds(to: Selector(("setContentInset:"))) {
            popover.setValue(NSEdgeInsets(top: 0, left: 0, bottom: 0, right: 0), forKey: "contentInset")
        }
        popover.contentViewController = NSHostingController(
            rootView: MenuBarPanel(model: model)
                .onAppear { self.model.refresh() }
        )
    }

    private func configureMenu() {
        let settings = contextMenu.addItem(
            withTitle: "Settings…",
            action: #selector(openSettings),
            keyEquivalent: ","
        )
        settings.target = self

        let coffee = contextMenu.addItem(
            withTitle: "Buy me a coffee…",
            action: #selector(openBuyCoffee),
            keyEquivalent: ""
        )
        coffee.target = self

        let beer = contextMenu.addItem(
            withTitle: "Buy me a beer…",
            action: #selector(openBuyBeer),
            keyEquivalent: ""
        )
        beer.target = self

        contextMenu.addItem(.separator())

        let quit = contextMenu.addItem(
            withTitle: "Quit Soundpane",
            action: #selector(quit),
            keyEquivalent: "q"
        )
        quit.target = self
    }

    @objc private func handleStatusItemClick(_ sender: NSStatusBarButton) {
        logger.info("Status item received click")
        if let event = NSApp.currentEvent {
            let isContextClick = event.type == .rightMouseUp
                || (event.type == .leftMouseUp && event.modifierFlags.contains(.control))
            if isContextClick {
                presentContextMenu(on: sender)
                return
            }
        }
        togglePanel(on: sender)
    }

    private func togglePanel(on button: NSStatusBarButton) {
        if popover.isShown {
            closePanelIfShown()
            return
        }
        guard UsageLicenseGate.isAccepted else {
            closePanelImmediately()
            UsageLicenseWindowController.shared.presentRequired()
            return
        }
        model.refresh()
        NSApp.activate()
        popover.show(relativeTo: popoverAnchorRect(for: button), of: button, preferredEdge: .minY)
        logger.info("Opened menu bar panel; shown=\(self.popover.isShown, privacy: .public)")
        schedulePopoverReposition(to: button)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { [weak self] in
            self?.installOutsideClickMonitors()
        }
    }

    /// Re-anchor after SwiftUI lays out content (first open height is often wrong on the first frame).
    private func schedulePopoverReposition(to button: NSStatusBarButton) {
        repositionPopover(toStatusBarButton: button)
        for delay in [0.05, 0.15, 0.35] {
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
                guard let self, self.popover.isShown else { return }
                self.repositionPopover(toStatusBarButton: button)
            }
        }
    }

    private func repositionPopover(toStatusBarButton button: NSStatusBarButton) {
        guard popover.isShown else { return }
        alignPopover(toStatusBarButton: button)
    }

    /// Screen Y for the top edge of menu-style panels under the status item (popover + context menu).
    private func menuStylePanelTopScreenY(for button: NSStatusBarButton) -> CGFloat? {
        guard let buttonWindow = button.window else { return nil }
        let buttonFrame = buttonWindow.convertToScreen(button.convert(button.bounds, to: nil))
        let screen = NSScreen.screens.first { screen in
            screen.frame.intersects(buttonFrame) || screen.frame.contains(buttonFrame.origin)
        } ?? buttonWindow.screen ?? NSScreen.main
        guard let visible = screen?.visibleFrame else { return nil }
        let menuBarBottomY = max(buttonFrame.minY, visible.maxY)
        return menuBarBottomY - Self.panelGapBelowMenuBar
    }

    private func presentContextMenu(on button: NSStatusBarButton) {
        guard let buttonWindow = button.window,
              let topY = menuStylePanelTopScreenY(for: button)
        else {
            contextMenu.popUp(positioning: nil, at: NSPoint(x: 0, y: button.bounds.height), in: button)
            return
        }
        let buttonFrame = buttonWindow.convertToScreen(button.convert(button.bounds, to: nil))
        let pointInWindow = buttonWindow.convertPoint(fromScreen: NSPoint(x: buttonFrame.midX, y: topY))
        let pointInButton = button.convert(pointInWindow, from: nil)
        contextMenu.popUp(positioning: nil, at: pointInButton, in: button)
    }

    /// Bottom edge of the status button so the panel sits tight under the icon (no arrow padding).
    private func popoverAnchorRect(for button: NSStatusBarButton) -> NSRect {
        let bounds = button.bounds
        return NSRect(x: bounds.midX - 0.5, y: 0, width: 1, height: 0)
    }

    /// Place the window just under the menu bar; compensate for hidden popover arrow padding.
    private func alignPopover(toStatusBarButton button: NSStatusBarButton) {
        guard popover.isShown,
              let popoverWindow = popover.contentViewController?.view.window,
              let buttonWindow = button.window
        else { return }

        let buttonFrame = buttonWindow.convertToScreen(button.convert(button.bounds, to: nil))
        let screen = NSScreen.screens.first { screen in
            screen.frame.intersects(buttonFrame) || screen.frame.contains(buttonFrame.origin)
        } ?? buttonWindow.screen ?? NSScreen.main

        guard let visible = screen?.visibleFrame else { return }

        let margin: CGFloat = 8
        let desiredWindowTopY = menuStylePanelTopScreenY(for: button) ?? visible.maxY

        var origin = popoverWindow.frame.origin
        let size = popoverWindow.frame.size
        origin.y = desiredWindowTopY - size.height + Self.hiddenPopoverArrowPadding

        if origin.x < visible.minX + margin {
            origin.x = visible.minX + margin
        }
        if origin.x + size.width > visible.maxX - margin {
            origin.x = visible.maxX - size.width - margin
        }

        if origin != popoverWindow.frame.origin {
            popoverWindow.setFrameOrigin(origin)
        }
    }

    private func closePanelIfShown() {
        guard popover.isShown else { return }
        popover.performClose(nil)
    }

    private func closePanelImmediately() {
        guard popover.isShown else { return }
        popover.close()
        removeOutsideClickMonitors()
    }

    private func installOutsideClickMonitors() {
        removeOutsideClickMonitors()
        globalMouseDownMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.closePanelOnOutsideClick()
            }
        }
        localMouseDownMonitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] event in
            MainActor.assumeIsolated {
                guard let self, self.popover.isShown else { return }
                self.closePanelOnOutsideClick()
            }
            return event
        }
    }

    private func removeOutsideClickMonitors() {
        if let globalMouseDownMonitor {
            NSEvent.removeMonitor(globalMouseDownMonitor)
            self.globalMouseDownMonitor = nil
        }
        if let localMouseDownMonitor {
            NSEvent.removeMonitor(localMouseDownMonitor)
            self.localMouseDownMonitor = nil
        }
    }

    private func closePanelOnOutsideClick() {
        let click = NSEvent.mouseLocation
        guard shouldClosePopover(forMouseLocation: click) else { return }
        closePanelIfShown()
    }

    private func shouldClosePopover(forMouseLocation screenPoint: NSPoint) -> Bool {
        guard popover.isShown else { return false }
        if let popoverWindow = popover.contentViewController?.view.window,
           popoverWindow.frame.contains(screenPoint) {
            return false
        }
        if let button = statusItem.button, let window = button.window {
            let buttonFrame = window.convertToScreen(button.convert(button.bounds, to: nil))
            if buttonFrame.contains(screenPoint) {
                return false
            }
        }
        return true
    }

    func popoverDidShow(_ notification: Notification) {
        if let button = statusItem.button {
            applyPopoverWindowChrome()
            alignPopover(toStatusBarButton: button)
        }
    }

    private func applyPopoverWindowChrome() {
        guard let window = popover.contentViewController?.view.window else { return }
        window.isOpaque = false
        window.backgroundColor = .clear
        if window.responds(to: Selector(("setHasAnchor:"))) {
            window.setValue(false, forKey: "hasAnchor")
        }
        if let contentView = window.contentView {
            MenuBarExtraWindowConfigurator.tunePopoverWindowMaterials(in: contentView)
        }
    }

    func popoverDidClose(_ notification: Notification) {
        removeOutsideClickMonitors()
    }

    @objc private func openSettings() {
        logger.info("Settings menu action received")
        guard UsageLicenseGate.isAccepted else {
            closePanelImmediately()
            UsageLicenseWindowController.shared.presentRequired()
            return
        }
        SoundpanePreferences.open()
    }

    @objc private func openBuyCoffee() {
        SupportLinks.openBuyCoffee()
    }

    @objc private func openBuyBeer() {
        SupportLinks.openBuyBeer()
    }

    @objc private func quit() {
        NSApp.terminate(nil)
    }
}
