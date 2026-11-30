import AppKit
import SwiftUI

enum SoundPanePreferences {
  @MainActor
  static func open() {
    guard AppModelHolder.resolvedModel() != nil else { return }

    AppWindowPresentation.prepareForUserFacingWindow()
    NSApp.activate(ignoringOtherApps: true)

    if openSwiftUISettingsWindow() {
      scheduleCenterSwiftUISettingsWindows()
      return
    }
    SettingsWindowController.shared.present()
  }

  @MainActor
  private static func openSwiftUISettingsWindow() -> Bool {
    let selector = Selector(("showSettingsWindow:"))
    guard NSApp.responds(to: selector) else { return false }
    return NSApp.sendAction(selector, to: nil, from: nil)
  }

  @MainActor
  private static func scheduleCenterSwiftUISettingsWindows(attempt: Int = 0) {
    let delay = attempt == 0 ? 0.0 : 0.06
    DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
      let settingsWindows = NSApp.windows.filter { AppWindows.isSettingsWindow($0) }
      if settingsWindows.isEmpty, attempt < 4 {
        scheduleCenterSwiftUISettingsWindows(attempt: attempt + 1)
        return
      }
      if settingsWindows.isEmpty {
        SettingsWindowController.shared.present()
        return
      }
      for window in settingsWindows {
        AppWindowPresentation.centerOnActiveScreen(window)
        AppWindowPresentation.presentKeyWindow(window)
      }
    }
  }
}