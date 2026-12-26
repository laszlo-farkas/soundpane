import AppKit
import SwiftUI
import os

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
  private let logger = Logger(subsystem: "com.laszlo-farkas.soundpane", category: "windows")

  private(set) var window: NSWindow?

  var trackedWindow: NSWindow? { window }

  var isWindowVisible: Bool {
    window?.isVisible == true
  }

  var isVisible: Bool { isWindowVisible }

  func owns(_ window: NSWindow) -> Bool {
    window === self.window
  }

  func present(on screen: NSScreen?, page: SoundpaneSettingsPage? = nil) {
    guard let model = AppModelHolder.resolvedModel() else {
      logger.error("Settings presentation requested before model installation")
      return
    }
    let existing = self.window
    let window = existing ?? createWindow(model: model, page: page ?? .general)
    if existing != nil, let page {
      window.contentView = NSHostingView(rootView: SettingsPanel(model: model, initialPage: page))
    }
    if !window.isVisible || (screen != nil && window.screen != screen) {
      AppWindowPresentation.centerOnActiveScreen(window, preferredScreen: screen)
    }
    AppWindowPresentation.presentKeyWindow(window)
  }

  private func createWindow(model: SoundpaneModel, page: SoundpaneSettingsPage) -> NSWindow {
    let window = NSWindow(
      contentRect: NSRect(x: 0, y: 0, width: 810, height: 640),
      styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
      backing: .buffered,
      defer: false
    )
    window.title = "Soundpane Settings"
    window.identifier = AppWindows.settingsWindowID
    window.toolbarStyle = .unified
    window.minSize = NSSize(width: 730, height: 600)
    if #available(macOS 26, *) {
      window.isOpaque = false
      window.backgroundColor = .clear
      window.titlebarAppearsTransparent = true
      window.titleVisibility = .hidden
    }
    window.contentView = NSHostingView(rootView: SettingsPanel(model: model, initialPage: page))
    window.setContentSize(NSSize(width: 810, height: 640))
    window.isReleasedWhenClosed = false
    window.hidesOnDeactivate = false
    window.isMovableByWindowBackground = false
    window.delegate = self
    self.window = window
    return window
  }

  func windowWillClose(_ notification: Notification) {
    self.window = nil
    DispatchQueue.main.async {
      AppWindowPresentation.restoreAccessoryIfIdle()
    }
  }
}
