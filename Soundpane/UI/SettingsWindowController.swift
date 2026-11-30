import AppKit
import SwiftUI

@MainActor
enum AppModelHolder {
  private(set) static var model: SoundpaneModel?

  static func install(_ model: SoundpaneModel) {
    self.model = model
  }

  static func resolvedModel() -> SoundpaneModel? {
    model
  }
}

@MainActor
final class SettingsWindowController: NSObject, NSWindowDelegate {
  static let shared = SettingsWindowController()

  private var window: NSWindow?

  var isVisible: Bool {
    if let window, window.isVisible { return true }
    return AppWindows.hasVisibleSettings
  }

  func present() {
    guard let model = AppModelHolder.resolvedModel() else { return }

    if let window {
      AppWindowPresentation.centerOnActiveScreen(window)
      AppWindowPresentation.presentKeyWindow(window)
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
    window.title = "Soundpane Settings"
    window.contentMinSize = NSSize(width: 420, height: 420)
    window.contentViewController = hosting
    window.isReleasedWhenClosed = false
    window.hidesOnDeactivate = false
    window.isMovableByWindowBackground = false
    window.delegate = self
    self.window = window

    AppWindowPresentation.centerOnActiveScreen(window)
    AppWindowPresentation.presentKeyWindow(window)
  }

  func windowWillClose(_ notification: Notification) {
    self.window = nil
    DispatchQueue.main.async {
      AppWindowPresentation.restoreAccessoryIfIdle()
    }
  }
}