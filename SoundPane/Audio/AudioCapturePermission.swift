import AudioToolbox
import CoreAudio
import Foundation
import os

/// Triggers the macOS **System Audio Recording** prompt using the public process-tap API (no private TCC SPI).
enum AudioCapturePermission {
    private static let promptedKey = "com.laszlo-farkas.soundpane.audioCapturePrompted"
    private static let logger = Logger(subsystem: SoundPaneIdentity.bundleID, category: "permission")

    static func requestOnFirstLaunchIfNeeded() {
        guard !UserDefaults.standard.bool(forKey: promptedKey) else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
            runProbe()
        }
    }

    private static func runProbe() {
        let finished: Bool
        defer {
            UserDefaults.standard.set(true, forKey: promptedKey)
            if finished {
                logger.info("System audio recording permission probe finished.")
            } else {
                logger.notice("System audio recording permission was not granted yet.")
            }
        }
        finished = probeTapCreation()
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
        description.name = "SoundPane"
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