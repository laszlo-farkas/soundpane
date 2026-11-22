import AppKit
import SwiftUI

@main
struct SoundPaneApp: App {
    @NSApplicationDelegateAdaptor(SoundPaneDelegate.self) private var delegate

    var body: some Scene {
        MenuBarExtra {
            MenuBarPanel(model: delegate.model)
        } label: {
            Image(systemName: "speaker.wave.2.fill")
                .accessibilityLabel("SoundPane")
        }
        .menuBarExtraStyle(.window)
    }
}

@MainActor
final class SoundPaneDelegate: NSObject, NSApplicationDelegate {
    let model = SoundPaneModel(
        store: SettingsStore(),
        engine: CoreAudioRoutingEngine(),
        system: CoreAudioSystem()
    )

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
    }

    func applicationWillTerminate(_ notification: Notification) {
        model.shutdown()
    }
}
