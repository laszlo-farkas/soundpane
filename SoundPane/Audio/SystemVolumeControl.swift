import CoreAudio
import Foundation

enum SystemVolumeControl {
    private static let scope = kAudioObjectPropertyScopeOutput
    private static let element: UInt32 = 0

    static func read(deviceID: AudioObjectID) -> (volume: Double, isMuted: Bool, canControlVolume: Bool)? {
        let canControl = CoreAudioProperty.hasProperty(
            deviceID,
            kAudioDevicePropertyVolumeScalar,
            scope: scope,
            element: element
        )
        let volumeScalar = CoreAudioProperty.float32(
            deviceID,
            kAudioDevicePropertyVolumeScalar,
            scope: scope,
            element: element
        )
        let muted = (CoreAudioProperty.uint32(
            deviceID,
            kAudioDevicePropertyMute,
            scope: scope,
            element: element
        ) ?? 0) != 0
        guard canControl || volumeScalar != nil else { return nil }
        let volume = Double(volumeScalar ?? (muted ? 0 : 1))
        return (min(1, max(0, volume)), muted, canControl)
    }

    static func setVolume(deviceID: AudioObjectID, volume: Double) -> Bool {
        let clamped = Float32(min(1, max(0, volume)))
        if CoreAudioProperty.setFloat32(
            deviceID,
            kAudioDevicePropertyVolumeScalar,
            value: clamped,
            scope: scope,
            element: element
        ) {
            return true
        }
        if clamped > 0 {
            _ = setMuted(deviceID: deviceID, isMuted: false)
        }
        return CoreAudioProperty.setFloat32(
            deviceID,
            kAudioDevicePropertyVolumeScalar,
            value: clamped,
            scope: scope,
            element: element
        )
    }

    static func setMuted(deviceID: AudioObjectID, isMuted: Bool) -> Bool {
        CoreAudioProperty.setUInt32(
            deviceID,
            kAudioDevicePropertyMute,
            value: isMuted ? 1 : 0,
            scope: scope,
            element: element
        )
    }
}