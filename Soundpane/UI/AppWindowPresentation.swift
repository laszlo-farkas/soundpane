import AppKit

@MainActor
enum AppWindows {
  static func isSettingsWindow(_ window: NSWindow) -> Bool {
    let title = window.title
    if title == "Soundpane Settings" { return true }
    if title.hasSuffix("Settings") { return true }
    return false
  }

  static var hasVisibleSettings: Bool {
    NSApp.windows.contains { $0.isVisible && isSettingsWindow($0) }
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
  static func prepareForUserFacingWindow() {
    NSApp.setActivationPolicy(.regular)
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
    window.collectionBehavior.insert([.moveToActiveSpace, .fullScreenAuxiliary])
    window.layoutIfNeeded()
    window.makeKeyAndOrderFront(nil)
    window.orderFrontRegardless()
    NSApp.activate(ignoringOtherApps: true)
    NSRunningApplication.current.activate(options: [.activateAllWindows, .activateIgnoringOtherApps])
  }

  static func restoreAccessoryIfIdle() {
    guard !AppWindows.hasVisibleAppDialog else { return }
    let hasOtherKeyWindow = NSApp.windows.contains {
      $0.isVisible && $0.canBecomeKey && !isEphemeralWindow($0)
    }
    guard !hasOtherKeyWindow else { return }
    NSApp.setActivationPolicy(.accessory)
  }

  private static func isEphemeralWindow(_ window: NSWindow) -> Bool {
    window.className.contains("StatusBar")
  }
}