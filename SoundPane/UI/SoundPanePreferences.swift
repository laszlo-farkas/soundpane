import AppKit

enum SoundPanePreferences {
    @MainActor
    static func open() {
        SettingsWindowController.shared.present()
    }
}