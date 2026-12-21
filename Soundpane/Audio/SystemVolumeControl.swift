import AudioToolbox
import CoreAudio
import Foundation

/// Reads and writes the output volume exposed by the menu bar / Control Center slider.
/// The 3.5 mm jack and USB DACs often expose mute/volume on both output and global HAL elements.
enum SystemVolumeControl {
    private enum ControlKind: Equatable {
        case virtualMain
        case scalar(scope: AudioObjectPropertyScope, element: UInt32)
        case stereoPair
    }

    static func read(deviceID: AudioObjectID) -> (volume: Double, isMuted: Bool, canControlVolume: Bool)? {
        let uid = CoreAudioProperty.string(deviceID, kAudioDevicePropertyDeviceUID)
        let writers = allWritableControls(on: deviceID)
        let volume = presentationVolume(on: deviceID)
        if let uid, volume > 0.000_1 {
            OutputVolumeRecall.remember(uid: uid, volume: volume)
        }
        let isMuted = effectiveIsMuted(deviceID: deviceID, volume: volume)
        if !writers.isEmpty {
            return (volume, isMuted, true)
        }
        guard volume > 0 || isMuted || canSetMute(deviceID) else { return nil }
        return (volume, isMuted, false)
    }

    static func setVolume(deviceID: AudioObjectID, volume: Double) -> Bool {
        let writers = allWritableControls(on: deviceID)
        guard !writers.isEmpty else { return false }
        let clamped = Float32(min(1, max(0, volume)))
        if clamped > 0.000_1,
           let uid = CoreAudioProperty.string(deviceID, kAudioDevicePropertyDeviceUID) {
            OutputVolumeRecall.remember(uid: uid, volume: Double(clamped))
        }
        if clamped > 0.000_1 {
            _ = clearHardwareMute(deviceID)
        }
        return writers.contains { writeScalar($0, deviceID: deviceID, value: clamped) }
    }

    /// Unmute must clear hardware mute and restore every software volume path (not only the first writable property).
    static func setMuted(deviceID: AudioObjectID, isMuted: Bool) -> Bool {
        let writers = allWritableControls(on: deviceID)
        let uid = CoreAudioProperty.string(deviceID, kAudioDevicePropertyDeviceUID) ?? ""

        if isMuted {
            let current = presentationVolume(on: deviceID)
            if current > 0.000_1, !uid.isEmpty {
                OutputVolumeRecall.remember(uid: uid, volume: current)
            }
            let zeroed = writers.contains { writeScalar($0, deviceID: deviceID, value: 0) }
            if zeroed { return true }
            return setHardwareMute(deviceID, muted: true)
        }

        var ok = setHardwareMute(deviceID, muted: false)
        guard !writers.isEmpty else { return ok }
        let current = presentationVolume(on: deviceID)
        let target = Float32(OutputVolumeRecall.restoreTarget(uid: uid, current: current))
        for writer in writers {
            ok = writeScalar(writer, deviceID: deviceID, value: target) || ok
        }
        return ok
    }

    private static func presentationVolume(on deviceID: AudioObjectID) -> Double {
        let samples = volumeSamples(on: deviceID)
        guard let peak = samples.max() else { return 0 }
        return min(1, max(0, Double(peak)))
    }

    /// Jack outputs sometimes keep one scalar at zero after sleep while another path still reports level.
    private static func volumeSamples(on deviceID: AudioObjectID) -> [Float32] {
        var samples: [Float32] = []
        if let virtualMain = readVirtualMain(deviceID) {
            samples.append(virtualMain)
        }
        let scalars: [(AudioObjectPropertyScope, UInt32)] = [
            (kAudioObjectPropertyScopeOutput, 0),
            (kAudioObjectPropertyScopeOutput, kAudioObjectPropertyElementMain),
            (kAudioObjectPropertyScopeGlobal, kAudioObjectPropertyElementMain),
        ]
        for (scope, element) in scalars {
            if let value = CoreAudioProperty.float32(
                deviceID,
                kAudioDevicePropertyVolumeScalar,
                scope: scope,
                element: element
            ) {
                samples.append(value)
            }
        }
        if let pair = readStereoPair(deviceID) {
            samples.append(pair)
        }
        return samples
    }

    private static func allWritableControls(on deviceID: AudioObjectID) -> [ControlKind] {
        var kinds: [ControlKind] = []
        if CoreAudioProperty.isPropertySettable(
            deviceID,
            kAudioHardwareServiceDeviceProperty_VirtualMainVolume,
            scope: kAudioObjectPropertyScopeOutput,
            element: kAudioObjectPropertyElementMain
        ) {
            kinds.append(.virtualMain)
        }

        let channels: [(AudioObjectPropertyScope, UInt32)] = [
            (kAudioObjectPropertyScopeOutput, 0),
            (kAudioObjectPropertyScopeOutput, kAudioObjectPropertyElementMain),
            (kAudioObjectPropertyScopeGlobal, kAudioObjectPropertyElementMain),
        ]
        for (scope, element) in channels {
            if CoreAudioProperty.isPropertySettable(deviceID, kAudioDevicePropertyVolumeScalar, scope: scope, element: element) {
                let kind = ControlKind.scalar(scope: scope, element: element)
                if !kinds.contains(kind) {
                    kinds.append(kind)
                }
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
            kinds.append(.stereoPair)
        }

        return kinds
    }

    private static func readableScalar(on deviceID: AudioObjectID) -> Float32? {
        volumeSamples(on: deviceID).max()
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

    private static func effectiveIsMuted(deviceID: AudioObjectID, volume: Double) -> Bool {
        if readMuted(deviceID) { return true }
        return volume <= 0.000_1
    }

    @discardableResult
    private static func setHardwareMute(_ deviceID: AudioObjectID, muted: Bool) -> Bool {
        writeHardwareMute(deviceID, muted: muted)
    }

    @discardableResult
    private static func clearHardwareMute(_ deviceID: AudioObjectID) -> Bool {
        setHardwareMute(deviceID, muted: false)
    }

    private static func readMuted(_ deviceID: AudioObjectID) -> Bool {
        muteElements(deviceID).contains { scope, element in
            (CoreAudioProperty.uint32(
                deviceID,
                kAudioDevicePropertyMute,
                scope: scope,
                element: element
            ) ?? 0) != 0
        }
    }

    private static func canSetMute(_ deviceID: AudioObjectID) -> Bool {
        muteElements(deviceID).contains { scope, element in
            CoreAudioProperty.isPropertySettable(
                deviceID,
                kAudioDevicePropertyMute,
                scope: scope,
                element: element
            )
        }
    }

    private static func muteElements(_ deviceID: AudioObjectID) -> [(AudioObjectPropertyScope, UInt32)] {
        [
            (kAudioObjectPropertyScopeOutput, 0),
            (kAudioObjectPropertyScopeOutput, kAudioObjectPropertyElementMain),
            (kAudioObjectPropertyScopeGlobal, kAudioObjectPropertyElementMain),
        ]
    }

    @discardableResult
    private static func writeHardwareMute(_ deviceID: AudioObjectID, muted: Bool) -> Bool {
        let value: UInt32 = muted ? 1 : 0
        var ok = false
        for (scope, element) in muteElements(deviceID) {
            guard CoreAudioProperty.isPropertySettable(
                deviceID,
                kAudioDevicePropertyMute,
                scope: scope,
                element: element
            ) else { continue }
            ok = CoreAudioProperty.setUInt32(
                deviceID,
                kAudioDevicePropertyMute,
                value: value,
                scope: scope,
                element: element
            ) || ok
        }
        return ok
    }
}
/// An input control is selected exclusively from the input scope. Never fall
/// back to a global or output control on a duplex device.
enum InputVolumeControl {
    private struct Property {
        let selector: AudioObjectPropertySelector
        let element: UInt32

        func read(_ device: AudioObjectID) -> Float32? {
            guard let value = CoreAudioProperty.float32(device, selector, scope: kAudioObjectPropertyScopeInput,
                                                        element: element), value.isFinite else { return nil }
            return min(1, max(0, value))
        }

        func isWritable(_ device: AudioObjectID) -> Bool {
            CoreAudioProperty.isPropertySettable(device, selector, scope: kAudioObjectPropertyScopeInput,
                                                 element: element)
        }

        func write(_ value: Float32, device: AudioObjectID) -> Bool {
            CoreAudioProperty.setFloat32(device, selector, value: value, scope: kAudioObjectPropertyScopeInput,
                                         element: element)
        }
    }

    private static let main = [
        Property(selector: kAudioHardwareServiceDeviceProperty_VirtualMainVolume,
                 element: kAudioObjectPropertyElementMain),
        Property(selector: kAudioDevicePropertyVolumeScalar, element: kAudioObjectPropertyElementMain)
    ]

    private static func channels(_ device: AudioObjectID) -> [Property] {
        let streams = CoreAudioProperty.inputStreams(device)
        guard !streams.isEmpty else { return [] }
        var elements = Set<UInt32>()
        for stream in streams {
            guard let first = CoreAudioProperty.uint32(stream, kAudioStreamPropertyStartingChannel),
                  let format = CoreAudioProperty.virtualFormat(stream), first > 0, first <= 32,
                  format.mChannelsPerFrame > 0, format.mChannelsPerFrame <= 33 - first else { return [] }
            for channel in first..<(first + format.mChannelsPerFrame) { elements.insert(channel) }
        }
        return elements.sorted().map { Property(selector: kAudioDevicePropertyVolumeScalar, element: $0) }
    }

    private static func properties(_ device: AudioObjectID) -> (read: [Property], write: [Property]) {
        let readableMain = main.filter { $0.read(device) != nil }
        if let writer = readableMain.first(where: { $0.isWritable(device) }) { return ([writer], [writer]) }
        let channelProperties = channels(device)
        if !channelProperties.isEmpty,
           channelProperties.allSatisfy({ $0.isWritable(device) && $0.read(device) != nil }) {
            return (channelProperties, channelProperties)
        }
        return (readableMain.isEmpty ? channelProperties : Array(readableMain.prefix(1)), [])
    }

    static func read(deviceID: AudioObjectID) -> (volume: Double?, writable: Bool) {
        let controls = properties(deviceID)
        return (controls.read.compactMap { $0.read(deviceID).map(Double.init) }.max(),
                !controls.write.isEmpty)
    }

    static func set(deviceID: AudioObjectID, volume: Double) -> Bool {
        guard volume.isFinite else { return false }
        let controls = properties(deviceID).write
        guard !controls.isEmpty else { return false }
        let value = Float32(min(1, max(0, volume)))
        // Multichannel input: report a failure if any channel refuses the
        // change; the caller re-reads hardware rather than claiming success.
        return controls.map { $0.write(value, device: deviceID) }.allSatisfy { $0 }
    }
}
