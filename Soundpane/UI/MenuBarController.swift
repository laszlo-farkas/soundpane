import AppKit
import SwiftUI
import os

/// Native `NSStatusItem` — left click toggles the panel; right click shows `NSMenu` (like Home Assistant).
@MainActor
final class MenuBarController: NSObject, NSWindowDelegate {
    private let logger = Logger(subsystem: "com.laszlo-farkas.soundpane", category: "menu")
    /// Gap between menu bar bottom and the panel’s visible top edge.
    private static let panelGapBelowMenuBar: CGFloat = 2

    private let model: SoundpaneModel
    private let statusItem: NSStatusItem
    private let panel: SoundpaneStatusPanel
    private var anchorButton: NSStatusBarButton?
    private var measuredSize: NSSize?
    private let contextMenu: NSMenu
    private var meterTimer: Timer?
    private var globalMouseDownMonitor: Any?
    private var localMouseDownMonitor: Any?
    private var resignActiveObserver: NSObjectProtocol?
    private var closePopoverObserver: NSObjectProtocol?

    init(model: SoundpaneModel) {
        self.model = model
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        panel = SoundpaneStatusPanel()
        contextMenu = NSMenu()
        super.init()
        configureMenu()
        configurePanel()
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
        meterTimer?.invalidate()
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

    private func configurePanel() {
        panel.delegate = self
        let host = NSHostingController(rootView: MenuBarPanel(model: model)
            .onGeometryChange(for: CGSize.self) { $0.size } action: { [weak self] size in
                guard let self, size.width > 0, size.height > 0 else { return }
                self.measuredSize = size
                self.alignPanel()
            })
        panel.contentViewController = host
    }

    private func configureMenu() {
        let settings = contextMenu.addItem(
            withTitle: "Settings…",
            action: #selector(openSettings),
            keyEquivalent: ","
        )
        settings.target = self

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
        if panel.isVisible {
            closePanelIfShown()
            return
        }
        guard UsageLicenseGate.isAccepted else {
            UsageLicenseWindowController.shared.presentRequired()
            return
        }
        model.refresh()
        anchorButton = button
        if let content = panel.contentViewController?.view {
            content.layoutSubtreeIfNeeded()
            let size = content.fittingSize
            if size.width > 0, size.height > 0 { measuredSize = size }
        }
        alignPanel()
        // The panel participates in the foreground Space without activating
        // Soundpane or asking macOS to bring another desktop to the front.
        panel.orderFrontRegardless()
        let settings = UserDefaults.standard
        let shown = settings.object(forKey: MixerSectionPreference.showInput) as? Bool ?? true
        let collapsed = settings.object(forKey: MixerSectionPreference.collapseInput) as? Bool ?? true
        model.setMixerVisible(panel.isVisible, inputSectionVisible: shown && !collapsed)
        startMeters()
        installOutsideClickMonitors()
        logger.info("Opened menu bar panel; shown=\(self.panel.isVisible, privacy: .public)")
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

    private func alignPanel() {
        guard let button = anchorButton, let buttonWindow = button.window else { return }
        let buttonFrame = buttonWindow.convertToScreen(button.convert(button.bounds, to: nil))
        guard let screen = NSScreen.screens.first(where: { $0.frame.intersects(buttonFrame) })
            ?? buttonWindow.screen ?? NSScreen.main else { return }
        let size = measuredSize ?? panel.frame.size
        // A fullscreen Space may report the whole screen as visible even when
        // the transient menu bar is showing. Stay below the actual status item.
        let topY = min(buttonFrame.minY, screen.visibleFrame.maxY) - Self.panelGapBelowMenuBar
        panel.setFrame(Self.panelFrame(size: size, buttonFrame: buttonFrame,
            topY: topY, screen: screen.visibleFrame), display: panel.isVisible)
    }

    static func panelFrame(size: NSSize, buttonFrame: NSRect, topY: CGFloat, screen: NSRect) -> NSRect {
        let margin: CGFloat = 8
        let width = min(size.width, max(1, screen.width - 2 * margin))
        let top = min(max(topY, screen.minY + 1), screen.maxY)
        let height = min(size.height, max(1, top - screen.minY - margin))
        let left = min(max(buttonFrame.midX - width / 2, screen.minX + margin),
                       screen.maxX - width - margin)
        return NSRect(x: left, y: top - height, width: width, height: height)
    }

    private func closePanelIfShown() {
        guard panel.isVisible, panel.attachedSheet == nil else { return }
        closePanelImmediately()
    }

    private func closePanelImmediately() {
        guard panel.isVisible else { return }
        if let sheet = panel.attachedSheet {
            panel.endSheet(sheet, returnCode: .cancel)
        }
        panel.orderOut(nil)
        stopMeters()
        model.setMixerVisible(false)
        anchorButton = nil
        removeOutsideClickMonitors()
    }

    private func startMeters() {
        stopMeters()
        let timer = Timer(timeInterval: 0.05, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                guard self.panel.isVisible else {
                    self.model.setMixerVisible(false)
                    self.stopMeters()
                    return
                }
                self.model.refreshMeterLevels()
            }
        }
        timer.tolerance = 0.01
        meterTimer = timer
        RunLoop.main.add(timer, forMode: .common)
        model.refreshMeterLevels()
    }

    private func stopMeters() {
        meterTimer?.invalidate()
        meterTimer = nil
    }

    private func installOutsideClickMonitors() {
        removeOutsideClickMonitors()
        globalMouseDownMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.closePanelOnOutsideClick()
            }
        }
        localMouseDownMonitor = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown, .keyDown]) { [weak self] event in
            let swallow = MainActor.assumeIsolated { () -> Bool in
                guard let self, self.panel.isVisible else { return false }
                if event.type == .keyDown {
                    if event.keyCode == 53, event.window === self.panel, self.panel.attachedSheet == nil {
                        self.closePanelIfShown()
                        return true
                    }
                    return false
                }
                if let eventWindow = event.window,
                   eventWindow === self.panel || eventWindow === self.panel.attachedSheet {
                    return false
                }
                self.closePanelOnOutsideClick()
                return false
            }
            return swallow ? nil : event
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
        guard panel.isVisible else { return false }
        if panel.frame.contains(screenPoint) {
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

    static func panelCollectionBehavior(from systemBehavior: NSWindow.CollectionBehavior) -> NSWindow.CollectionBehavior {
        var behavior = systemBehavior
        // Explicitly join the foreground app, not an app-owned full-screen space.
        // These alternatives must not be combined with the flags below.
        behavior.subtract([.primary, .auxiliary, .fullScreenPrimary, .fullScreenNone, .moveToActiveSpace])
        behavior.formUnion([.canJoinAllApplications, .canJoinAllSpaces, .fullScreenAuxiliary])
        return behavior
    }

    func windowWillClose(_ notification: Notification) {
        stopMeters()
        model.setMixerVisible(false)
        anchorButton = nil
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

    @objc private func quit() {
        NSApp.terminate(nil)
    }
}


/// A menu-level window that can receive focus without app/Space activation.
@MainActor
final class SoundpaneStatusPanel: NSPanel {
    init() {
        super.init(contentRect: NSRect(x: 0, y: 0, width: ControlCenterMetrics.panelWidth, height: 300),
            styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        title = "Soundpane Mixer"
        identifier = NSUserInterfaceItemIdentifier("com.laszlo-farkas.soundpane.mixer-panel")
        setAccessibilityLabel("Soundpane Mixer")
        isFloatingPanel = true
        level = .popUpMenu
        collectionBehavior = MenuBarController.panelCollectionBehavior(from: [])
        hidesOnDeactivate = false
        becomesKeyOnlyIfNeeded = false
        ignoresMouseEvents = false
        acceptsMouseMovedEvents = true
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        isMovable = false
        isReleasedWhenClosed = false
        animationBehavior = .none
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}
