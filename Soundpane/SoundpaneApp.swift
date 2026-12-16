import AppKit
import os

/// Routes the app menu’s **Settings…** (`showSettingsWindow:`) to our window.
/// Without this, switching to `.regular` shows an empty system settings window after removing SwiftUI `Settings { }`.
@objc(SoundpaneApplication)
final class SoundpaneApplication: NSApplication {
  @objc func showSettingsWindow(_ sender: Any?) {
    MainActor.assumeIsolated {
      SoundpanePreferences.open()
    }
  }

  @objc func showPreferencesWindow(_ sender: Any?) {
    showSettingsWindow(sender)
  }
}

@main
enum SoundpaneMain {
  static func main() {
    _ = SoundpaneApplication.shared
    let app = NSApplication.shared
    app.delegate = SoundpaneDelegate.shared
    app.run()
  }
}

@MainActor
final class SoundpaneDelegate: NSObject, NSApplicationDelegate {
  static let shared = SoundpaneDelegate()
  private let logger = Logger(subsystem: "com.laszlo-farkas.soundpane", category: "lifecycle")

  private(set) var model: SoundpaneModel?
  private var menuBar: MenuBarController?

  func applicationDidFinishLaunching(_ notification: Notification) {
    logger.info("Application finished launching")
    if ApplicationsFolderInstall.relocateToApplicationsIfNeeded() {
      return
    }
    NSApp.setActivationPolicy(.accessory)
    AppBundleIcon.installAsApplicationIcon()
    let audioQueue = DispatchQueue(label: "soundpane.audio-control", qos: .userInitiated)
    let model = SoundpaneModel(
      store: SettingsStore(),
      engine: CoreAudioRoutingEngine(queue: audioQueue),
      system: CoreAudioSystem(queue: audioQueue, workspaceNotifications: NSWorkspace.shared.notificationCenter),
      audioQueue: audioQueue
    )
    self.model = model
    AppModelHolder.install(model)
    menuBar = MenuBarController(model: model)
    logger.info("Menu bar controller installed")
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
    }

    NotificationCenter.default.addObserver(
      forName: NSWindow.willCloseNotification,
      object: nil,
      queue: .main
    ) { notification in
      guard let window = notification.object as? NSWindow else { return }
      guard AppWindows.shouldReconcileActivationOnClose(window) else { return }
      DispatchQueue.main.async {
        AppWindowPresentation.reconcileActivationPolicy()
      }
    }

    NotificationCenter.default.addObserver(
      forName: NSApplication.didResignActiveNotification,
      object: nil,
      queue: .main
    ) { _ in
      DispatchQueue.main.async {
        AppWindowPresentation.reconcileActivationPolicy()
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

  func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
    guard let model else { return .terminateNow }
    model.shutdown { sender.reply(toApplicationShouldTerminate: true) }
    return .terminateLater
  }
}
