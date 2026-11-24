import AudioToolbox
import CoreAudio
import Foundation

/// Reads and writes the output volume exposed by the menu bar / Control Center slider.
/// Bluetooth devices often use `VirtualMainVolume` instead of `VolumeScalar` on element 0.
enum SystemVolumeControl {
    private enum ControlKind: Equatable {
        case virtualMain
        case scalar(scope: AudioObjectPropertyScope, element: UInt32)
        case stereoPair
    }

    static func read(deviceID: AudioObjectID) -> (volume: Double, isMuted: Bool, canControlVolume: Bool)? {
        if let writer = writableControl(on: deviceID) {
            let volume = Double(readScalar(writer, deviceID: deviceID) ?? 0)
            let isMuted = readMuted(deviceID) || volume <= 0.000_1
            return (min(1, max(0, volume)), isMuted, true)
        }

        guard let volume = readableScalar(on: deviceID) else { return nil }
        let isMuted = readMuted(deviceID) || volume <= 0.000_1
        return (min(1, max(0, Double(volume))), isMuted, false)
    }

    static func setVolume(deviceID: AudioObjectID, volume: Double) -> Bool {
        guard let writer = writableControl(on: deviceID) else { return false }
        let clamped = Float32(min(1, max(0, volume)))
        if clamped > 0 {
            _ = setMuted(deviceID: deviceID, isMuted: false)
        }
        return writeScalar(writer, deviceID: deviceID, value: clamped)
    }

    static func setMuted(deviceID: AudioObjectID, isMuted: Bool) -> Bool {
        if canSetMute(deviceID) {
            return CoreAudioProperty.setUInt32(
                deviceID,
                kAudioDevicePropertyMute,
                value: isMuted ? 1 : 0,
                scope: kAudioObjectPropertyScopeOutput,
                element: 0
            ) || CoreAudioProperty.setUInt32(
                deviceID,
                kAudioDevicePropertyMute,
                value: isMuted ? 1 : 0,
                scope: kAudioObjectPropertyScopeOutput,
                element: kAudioObjectPropertyElementMain
            )
        }
        guard let writer = writableControl(on: deviceID) else { return false }
        return writeScalar(writer, deviceID: deviceID, value: isMuted ? 0 : 1)
    }

    private static func writableControl(on deviceID: AudioObjectID) -> ControlKind? {
        if CoreAudioProperty.isPropertySettable(
            deviceID,
            kAudioHardwareServiceDeviceProperty_VirtualMainVolume,
            scope: kAudioObjectPropertyScopeOutput,
            element: kAudioObjectPropertyElementMain
        ) {
            return .virtualMain
        }

        let channels: [(AudioObjectPropertyScope, UInt32)] = [
            (kAudioObjectPropertyScopeOutput, 0),
            (kAudioObjectPropertyScopeOutput, kAudioObjectPropertyElementMain),
            (kAudioObjectPropertyScopeGlobal, kAudioObjectPropertyElementMain),
        ]
        for (scope, element) in channels {
            if CoreAudioProperty.isPropertySettable(deviceID, kAudioDevicePropertyVolumeScalar, scope: scope, element: element) {
                return .scalar(scope: scope, element: element)
            }
        }

        if CoreAudioProperty.isPropertySettable(
            deviceID,
            kAudioDevicePropertyVolumeScalar,
            scope: kAudioObjectPropertyScopeOutput,
            element: 1
        ), CoreAudioProperty.isPropertySettable(
            deviceID,
            kAudioDevicePropertyVolumeScalar,
            scope: kAudioObjectPropertyScopeOutput,
            element: 2
        ) {
            return .stereoPair
        }

        return nil
    }

    private static func readableScalar(on deviceID: AudioObjectID) -> Float32? {
        if let main = readVirtualMain(deviceID) { return main }
        if let center = readScalar(.scalar(scope: kAudioObjectPropertyScopeOutput, element: 0), deviceID: deviceID) {
            return center
        }
        if let pair = readStereoPair(deviceID) { return pair }
        return nil
    }

    private static func readScalar(_ kind: ControlKind, deviceID: AudioObjectID) -> Float32? {
        switch kind {
        case .virtualMain:
            return readVirtualMain(deviceID)
        case let .scalar(scope, element):
            return CoreAudioProperty.float32(
                deviceID,
                kAudioDevicePropertyVolumeScalar,
                scope: scope,
                element: element
            )
        case .stereoPair:
            return readStereoPair(deviceID)
        }
    }

    private static func writeScalar(_ kind: ControlKind, deviceID: AudioObjectID, value: Float32) -> Bool {
        switch kind {
        case .virtualMain:
            return setVirtualMain(deviceID, value: value)
        case let .scalar(scope, element):
            return CoreAudioProperty.setFloat32(
                deviceID,
                kAudioDevicePropertyVolumeScalar,
                value: value,
                scope: scope,
                element: element
            )
        case .stereoPair:
            let left = CoreAudioProperty.setFloat32(
                deviceID,
                kAudioDevicePropertyVolumeScalar,
                value: value,
                scope: kAudioObjectPropertyScopeOutput,
                element: 1
            )
            let right = CoreAudioProperty.setFloat32(
                deviceID,
                kAudioDevicePropertyVolumeScalar,
                value: value,
                scope: kAudioObjectPropertyScopeOutput,
                element: 2
            )
            return left && right
        }
    }

    private static func readVirtualMain(_ deviceID: AudioObjectID) -> Float32? {
        CoreAudioProperty.float32(
            deviceID,
            kAudioHardwareServiceDeviceProperty_VirtualMainVolume,
            scope: kAudioObjectPropertyScopeOutput,
            element: kAudioObjectPropertyElementMain
        )
    }

    private static func setVirtualMain(_ deviceID: AudioObjectID, value: Float32) -> Bool {
        CoreAudioProperty.setFloat32(
            deviceID,
            kAudioHardwareServiceDeviceProperty_VirtualMainVolume,
            value: value,
            scope: kAudioObjectPropertyScopeOutput,
            element: kAudioObjectPropertyElementMain
        )
    }

    private static func readStereoPair(_ deviceID: AudioObjectID) -> Float32? {
        let left = CoreAudioProperty.float32(
            deviceID,
            kAudioDevicePropertyVolumeScalar,
            scope: kAudioObjectPropertyScopeOutput,
            element: 1
        )
        let right = CoreAudioProperty.float32(
            deviceID,
            kAudioDevicePropertyVolumeScalar,
            scope: kAudioObjectPropertyScopeOutput,
            element: 2
        )
        switch (left, right) {
        case let (.some(lhs), .some(rhs)):
            return (lhs + rhs) / 2
        case let (.some(single), .none), let (.none, .some(single)):
            return single
        case (.none, .none):
            return nil
        }
    }

    private static func readMuted(_ deviceID: AudioObjectID) -> Bool {
        (CoreAudioProperty.uint32(
            deviceID,
            kAudioDevicePropertyMute,
            scope: kAudioObjectPropertyScopeOutput,
            element: 0
        ) ?? 0) != 0
            || (CoreAudioProperty.uint32(
                deviceID,
                kAudioDevicePropertyMute,
                scope: kAudioObjectPropertyScopeOutput,
                element: kAudioObjectPropertyElementMain
            ) ?? 0) != 0
    }

    private static func canSetMute(_ deviceID: AudioObjectID) -> Bool {
        CoreAudioProperty.isPropertySettable(
            deviceID,
            kAudioDevicePropertyMute,
            scope: kAudioObjectPropertyScopeOutput,
            element: 0
        ) || CoreAudioProperty.isPropertySettable(
            deviceID,
            kAudioDevicePropertyMute,
            scope: kAudioObjectPropertyScopeOutput,
            element: kAudioObjectPropertyElementMain
        )
    }
}