import AppKit
import SwiftUI

@main
struct SoundpaneApp: App {
    @NSApplicationDelegateAdaptor(SoundpaneDelegate.self) private var delegate

    var body: some Scene {
        Settings {
            if let model = AppModelHolder.model {
                SettingsPanel(model: model)
            } else {
                Text("Soundpane is still starting…")
                    .padding()
            }
        }
    }
}

@MainActor
final class SoundpaneDelegate: NSObject, NSApplicationDelegate {
    private(set) var model: SoundpaneModel?
    private var menuBar: MenuBarController?

    func applicationDidFinishLaunching(_ notification: Notification) {
        if ApplicationsFolderInstall.relocateToApplicationsIfNeeded() {
            return
        }
        NSApp.setActivationPolicy(.accessory)
        AppBundleIcon.installAsApplicationIcon()
        let model = SoundpaneModel(
            store: SettingsStore(),
            engine: CoreAudioRoutingEngine(),
            system: CoreAudioSystem()
        )
        self.model = model
        AppModelHolder.install(model)
        menuBar = MenuBarController(model: model)
        NotificationCenter.default.addObserver(
            forName: AudioCapturePermission.grantedNotification,
            object: nil,
            queue: .main
        ) { [weak model] _ in
            model?.refresh()
        }
        NotificationCenter.default.addObserver(
            forName: UsageLicenseGate.acceptedNotification,
            object: nil,
            queue: .main
        ) { [weak model] _ in
            AudioCapturePermission.requestOnLaunchIfNeeded()
            model?.refresh()
            model?.updates.checkOnLaunchIfNeeded()
        }
        if UsageLicenseGate.isAccepted {
            AudioCapturePermission.requestOnLaunchIfNeeded()
            model.refresh()
            DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
                model.updates.checkOnLaunchIfNeeded()
            }
        } else {
            UsageLicenseWindowController.shared.presentRequiredIfNeeded()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                guard !UsageLicenseGate.isAccepted else { return }
                UsageLicenseWindowController.shared.presentRequired()
            }
        }

        NotificationCenter.default.addObserver(
            forName: NSWindow.willCloseNotification,
            object: nil,
            queue: .main
        ) { notification in
            guard let window = notification.object as? NSWindow else { return }
            guard AppWindows.isSettingsWindow(window) || window.title == "Soundpane" else { return }
            DispatchQueue.main.async {
                AppWindowPresentation.restoreAccessoryIfIdle()
            }
        }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if UsageLicenseGate.isAccepted {
            SoundpanePreferences.open()
        } else {
            UsageLicenseWindowController.shared.presentRequired()
        }
        return true
    }

    func applicationWillTerminate(_ notification: Notification) {
        model?.shutdown()
    }
}