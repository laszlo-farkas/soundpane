import AppKit
import SwiftUI

extension Notification.Name {
  static let soundpaneCloseMenuPopover = Notification.Name("SoundpaneCloseMenuPopover")
}

enum SoundpanePreferences {
  @MainActor
  static func open() {
    guard AppModelHolder.resolvedModel() != nil else { return }

    NotificationCenter.default.post(name: .soundpaneCloseMenuPopover, object: nil)
    AppWindowPresentation.prepareForUserFacingWindow()
    NSApp.unhide(nil)

    DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) {
      SettingsWindowController.shared.present()
    }
  }
}