import AppKit
import Foundation

/// Copies Soundpane into `/Applications` when launched from Downloads, Desktop, a disk image, etc.
@MainActor
enum ApplicationsFolderInstall {
  private static let destinationName = "Soundpane.app"

  /// When `true`, the current process should exit immediately (relaunch is in progress).
  @discardableResult
  static func relocateToApplicationsIfNeeded() -> Bool {
    guard shouldRelocate else { return false }
    switch copyToApplicationsAndRelaunch() {
    case .relaunching:
      return true
    case .continuingWithoutInstall:
      return false
    }
  }

  private enum RelocateOutcome {
    case relaunching
    case continuingWithoutInstall
  }

  private static var shouldRelocate: Bool {
    if isInstalledInApplicationsFolder() { return false }
    #if DEBUG
    if isDeveloperRuntime { return false }
    #endif
    return true
  }

  private static func isInstalledInApplicationsFolder() -> Bool {
    let bundle = Bundle.main.bundleURL.standardizedFileURL
    guard bundle.lastPathComponent == destinationName else { return false }
    return bundle.deletingLastPathComponent().path == "/Applications"
  }

  #if DEBUG
  private static var isDeveloperRuntime: Bool {
    let path = Bundle.main.bundleURL.path
    return path.contains("/DerivedData/")
      || path.contains("/Build/Products/")
      || path.contains("/Xcode/")
  }
  #endif

  private static var destinationURL: URL {
    URL(fileURLWithPath: "/Applications", isDirectory: true).appendingPathComponent(destinationName, isDirectory: true)
  }

  private static func copyToApplicationsAndRelaunch() -> RelocateOutcome {
    let source = Bundle.main.bundleURL.standardizedFileURL
    let destination = destinationURL.standardizedFileURL
    let fm = FileManager.default

    do {
      if fm.fileExists(atPath: destination.path) {
        try fm.trashItem(at: destination, resultingItemURL: nil)
      }
      try fm.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
      try fm.copyItem(at: source, to: destination)
      stripQuarantine(at: destination)
    } catch {
      presentInstallFailedAlert(source: source, error: error)
      return .continuingWithoutInstall
    }

    let config = NSWorkspace.OpenConfiguration()
    config.promptsUserIfNeeded = true
    config.activates = true

    NSWorkspace.shared.openApplication(at: destination, configuration: config) { _, openError in
      DispatchQueue.main.async {
        if let openError {
          presentInstallFailedAlert(source: source, error: openError)
        } else {
          NSApp.terminate(nil)
        }
      }
    }
    return .relaunching
  }

  private static func stripQuarantine(at bundleURL: URL) {
    bundleURL.withUnsafeFileSystemRepresentation { path in
      guard let path else { return }
      removexattr(path, "com.apple.quarantine", 0)
    }
  }

  private static func presentInstallFailedAlert(source: URL, error: Error) {
    let alert = NSAlert()
    alert.messageText = "Move Soundpane to Applications"
    alert.informativeText = """
    Soundpane works best from the Applications folder. Automatic install failed (\(error.localizedDescription)).

    Drag Soundpane.app from Finder into Applications, then open it from there.
    """
    alert.alertStyle = .warning
    alert.addButton(withTitle: "Show in Finder")
    alert.addButton(withTitle: "Continue Anyway")
    let choice = alert.runModal()
    if choice == .alertFirstButtonReturn {
      NSWorkspace.shared.activateFileViewerSelecting([source])
    }
  }
}