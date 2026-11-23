import AppKit
import SwiftUI

/// Native `NSStatusItem` — left click toggles the panel; right click shows `NSMenu` (like Home Assistant).
@MainActor
final class MenuBarController: NSObject, NSPopoverDelegate {
    private let model: SoundPaneModel
    private let statusItem: NSStatusItem
    private let popover: NSPopover
    private let contextMenu: NSMenu
    private var globalMouseDownMonitor: Any?
    private var localMouseDownMonitor: Any?
    private var resignActiveObserver: NSObjectProtocol?

    init(model: SoundPaneModel) {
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
                self?.closePanelIfShown()
            }
        }
    }

    deinit {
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
            accessibilityDescription: "SoundPane"
        )?.withSymbolConfiguration(config)
        button.toolTip = "SoundPane"
        button.target = self
        button.action = #selector(handleStatusItemClick(_:))
        button.sendAction(on: [.leftMouseUp, .rightMouseUp])
    }

    private func configurePopover() {
        popover.behavior = .transient
        popover.animates = true
        popover.delegate = self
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

        contextMenu.addItem(.separator())

        let quit = contextMenu.addItem(
            withTitle: "Quit SoundPane",
            action: #selector(quit),
            keyEquivalent: "q"
        )
        quit.target = self
    }

    @objc private func handleStatusItemClick(_ sender: NSStatusBarButton) {
        guard let event = NSApp.currentEvent else { return }
        let isContextClick = event.type == .rightMouseUp
            || (event.type == .leftMouseUp && event.modifierFlags.contains(.control))
        if isContextClick {
            contextMenu.popUp(
                positioning: nil,
                at: NSPoint(x: 0, y: sender.bounds.height + 2),
                in: sender
            )
            return
        }
        togglePanel(on: sender)
    }

    private func togglePanel(on button: NSStatusBarButton) {
        if popover.isShown {
            closePanelIfShown()
            return
        }
        model.refresh()
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        installOutsideClickMonitors()
    }

    private func closePanelIfShown() {
        guard popover.isShown else { return }
        popover.performClose(nil)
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
                self?.closePanelOnOutsideClick()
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

    func popoverDidClose(_ notification: Notification) {
        removeOutsideClickMonitors()
    }

    @objc private func openSettings() {
        SoundPanePreferences.open()
    }

    @objc private func quit() {
        NSApp.terminate(nil)
    }
}