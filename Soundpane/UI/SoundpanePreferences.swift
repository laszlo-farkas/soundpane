import AppKit
import SwiftUI
import os

extension Notification.Name {
  static let soundpaneCloseMenuPopover = Notification.Name("SoundpaneCloseMenuPopover")
}

enum MixerSectionPreference {
    static let showOutput = "mixer.showOutput"
    static let showInput = "mixer.showInput"
    static let collapseOutput = "mixer.collapseOutput"
    static let collapseInput = "mixer.collapseInput"
}

enum SoundpanePreferences {
  private static let logger = Logger(subsystem: SoundpaneIdentity.bundleID, category: "windows")

  @MainActor
  static func open(page: SoundpaneSettingsPage? = nil) {
    guard AppModelHolder.resolvedModel() != nil else { return }

    logger.info("Received Settings action")
    let screen = AppWindowPresentation.activeScreen()
    NotificationCenter.default.post(name: .soundpaneCloseMenuPopover, object: nil)
    SettingsWindowController.shared.present(on: screen, page: page)
  }
}
