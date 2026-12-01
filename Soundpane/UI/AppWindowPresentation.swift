import AppKit
import os

@MainActor
enum AppWindows {
  static let settingsWindowID = NSUserInterfaceItemIdentifier("com.laszlo-farkas.soundpane.settings")

  static func isSettingsWindow(_ window: NSWindow) -> Bool {
    window.identifier == settingsWindowID || window.title == "Soundpane Settings"
  }

  static func isGhostSettingsWindow(_ window: NSWindow) -> Bool {
    if window.identifier == settingsWindowID { return false }
    if window.title == "Soundpane" { return false }
    let title = window.title
    return title == "Settings"
      || (title == "Soundpane Settings" && window.contentViewController == nil)
      || (title.isEmpty && window.contentViewController == nil)
  }

  static func shouldReconcileActivationOnClose(_ window: NSWindow) -> Bool {
    isSettingsWindow(window) || isGhostSettingsWindow(window) || window.title == "Soundpane"
  }

  static var hasVisibleSettings: Bool {
    SettingsWindowController.shared.isWindowVisible
  }

  static var hasVisibleLicense: Bool {
    UsageLicenseWindowController.shared.isWindowVisible
  }

  static var hasVisibleAppDialog: Bool {
    hasVisibleSettings || hasVisibleLicense
  }
}

@MainActor
enum AppWindowPresentation {
  private static let logger = Logger(subsystem: "com.laszlo-farkas.soundpane", category: "windows")

  static func prepareForUserFacingWindow() {
    let changed = NSApp.setActivationPolicy(.regular)
    logger.info("Prepared app for window presentation; changedPolicy=\(changed, privacy: .public), policy=\(String(describing: NSApp.activationPolicy), privacy: .public)")
  }

  /// Screen where the user is working: key window, then main window, then pointer, then main display.
  static func activeScreen() -> NSScreen? {
    if let screen = NSApp.keyWindow?.screen { return screen }
    if let screen = NSApp.mainWindow?.screen { return screen }
    let pointer = NSEvent.mouseLocation
    for screen in NSScreen.screens where screen.frame.contains(pointer) {
      return screen
    }
    return NSScreen.main
  }

  static func centerOnActiveScreen(_ window: NSWindow) {
    window.layoutIfNeeded()
    guard let visible = activeScreen()?.visibleFrame else {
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

  static func presentKeyWindow(_ window: NSWindow) {
    prepareForUserFacingWindow()
    NSApp.unhide(nil)
    window.collectionBehavior.formUnion([.moveToActiveSpace, .fullScreenAuxiliary])
    window.layoutIfNeeded()

    // Agent/menu-bar apps can still be deactivated during the accessory -> regular
    // transition. Order the window unconditionally, then activate it after AppKit
    // has applied the new policy. This is shared by Settings and the first-run terms.
    window.orderFrontRegardless()
    NSApp.activate()
    NSRunningApplication.current.activate(options: [.activateAllWindows])
    window.makeKeyAndOrderFront(nil)

    for delay in [0.08, 0.3] {
      DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
        guard window.isVisible else {
          logger.error("Window did not become visible after activation; title=\(window.title, privacy: .public), policy=\(String(describing: NSApp.activationPolicy), privacy: .public)")
          return
        }
        if window.isMiniaturized { window.deminiaturize(nil) }
        NSApp.unhide(nil)
        NSApp.activate()
        window.orderFrontRegardless()
        window.makeKeyAndOrderFront(nil)
        logger.info("Presented window; title=\(window.title, privacy: .public), visible=\(window.isVisible, privacy: .public), key=\(window.isKeyWindow, privacy: .public), policy=\(String(describing: NSApp.activationPolicy), privacy: .public)")
      }
    }
  }

  static func restoreAccessoryIfIdle() {
    reconcileActivationPolicy()
  }

  /// Drop back to menu-bar–only presence when no settings/terms UI is on screen.
  static func reconcileActivationPolicy() {
    closeGhostSettingsWindows(keeping: SettingsWindowController.shared.trackedWindow)
    guard !AppWindows.hasVisibleAppDialog else { return }
    guard !hasOtherVisibleAppChrome() else { return }
    NSApp.setActivationPolicy(.accessory)
  }

  private static func hasOtherVisibleAppChrome() -> Bool {
    NSApp.windows.contains { window in
      guard window.isVisible else { return false }
      if window is NSPanel, window.level == .popUpMenu { return false }
      if SettingsWindowController.shared.owns(window) { return true }
      if window.title == "Soundpane", UsageLicenseWindowController.shared.isWindowVisible { return true }
      if AppWindows.isGhostSettingsWindow(window) { return true }
      return false
    }
  }

  static func closeGhostSettingsWindows(keeping keeper: NSWindow?) {
    for candidate in NSApp.windows where AppWindows.isGhostSettingsWindow(candidate) {
      guard candidate !== keeper else { continue }
      candidate.orderOut(nil)
      candidate.close()
    }
  }
}
