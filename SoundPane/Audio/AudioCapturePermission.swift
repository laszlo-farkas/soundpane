import AudioToolbox
import CoreAudio
import Foundation
import os

/// Triggers the macOS **System Audio Recording** prompt using the public process-tap API (no private TCC SPI).
enum AudioCapturePermission {
    static let grantedNotification = Notification.Name("com.laszlo-farkas.soundpane.audioCaptureGranted")

    private static let grantedKey = "com.laszlo-farkas.soundpane.audioCaptureGranted"
    private static let logger = Logger(subsystem: SoundPaneIdentity.bundleID, category: "permission")

    /// Show the system prompt as soon as the app starts, and on later launches until capture works.
    static func requestOnLaunchIfNeeded() {
        guard !UserDefaults.standard.bool(forKey: grantedKey) else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
            _ = runProbe()
        }
    }

    /// Call when route setup fails with a permission error (e.g. user revoked access in Settings).
    static func clearStoredGrant() {
        UserDefaults.standard.removeObject(forKey: grantedKey)
    }

    @discardableResult
    private static func runProbe() -> Bool {
        if probeTapCreation() {
            UserDefaults.standard.set(true, forKey: grantedKey)
            logger.info("System audio recording permission is active.")
            NotificationCenter.default.post(name: grantedNotification, object: nil)
            return true
        }
        logger.notice("System audio recording permission was not granted yet.")
        return false
    }

    @discardableResult
    private static func probeTapCreation() -> Bool {
        var exclude: [AudioObjectID] = []
        let ownPID = pid_t(ProcessInfo.processInfo.processIdentifier)
        if let selfProcess = CoreAudioProperty.processObjectID(forPID: ownPID) {
            exclude.append(selfProcess)
        }

        let description = CATapDescription(stereoGlobalTapButExcludeProcesses: exclude)
        description.uuid = UUID()
        description.name = "Soundpane"
        description.isPrivate = true
        description.muteBehavior = .unmuted

        var tapID = AudioObjectID(kAudioObjectUnknown)
        let status = AudioHardwareCreateProcessTap(description, &tapID)
        defer {
            if tapID != kAudioObjectUnknown {
                AudioHardwareDestroyProcessTap(tapID)
            }
        }
        if status == noErr, tapID != kAudioObjectUnknown {
            return true
        }
        logger.debug("Process tap probe status \(status, privacy: .public)")
        return false
    }
}