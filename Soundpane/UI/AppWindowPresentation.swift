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

  static func centerOnActiveScreen(_ window: NSWindow, preferredScreen: NSScreen? = nil) {
    window.layoutIfNeeded()
    guard let visible = (preferredScreen ?? activeScreen())?.visibleFrame else {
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

  private static var presentationGeneration: UInt64 = 0

  static func presentKeyWindow(_ window: NSWindow) {
    presentationGeneration &+= 1
    let generation = presentationGeneration
    prepareForUserFacingWindow()
    NSApp.unhide(nil)
    if window.isMiniaturized { window.deminiaturize(nil) }
    window.collectionBehavior.formUnion([.moveToActiveSpace, .fullScreenAuxiliary])
    window.orderFrontRegardless()

    // Allow AppKit one turn to apply the accessory -> regular transition.
    // Never reclaim focus with delayed activation retries after another action.
    DispatchQueue.main.async { [weak window] in
      guard presentationGeneration == generation, let window, window.isVisible else { return }
      if !NSApp.isActive { NSApp.activate() }
      window.makeKeyAndOrderFront(nil)
      logger.info("Presented window; settings=\(AppWindows.isSettingsWindow(window), privacy: .public), visible=\(window.isVisible, privacy: .public), key=\(window.isKeyWindow, privacy: .public)")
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
