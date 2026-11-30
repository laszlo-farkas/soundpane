import CoreAudio
import Foundation

/// Noise-control modes exposed by BTAudioHAL on Apple headphones (undocumented `lstm` / `lsms`).
enum HeadphoneListeningMode: String, CaseIterable, Identifiable, Sendable {
    case off
    case transparency
    case adaptive
    case noiseCancellation

    var id: String { rawValue }

    var label: String {
        switch self {
        case .off: "Off"
        case .transparency: "Transparency"
        case .adaptive: "Adaptive"
        case .noiseCancellation: "Noise Cancellation"
        }
    }

    /// SF Symbol names aligned with Control Center–style noise control affordances.
    var symbolName: String {
        switch self {
        case .off: "speaker.wave.2"
        case .transparency: "ear"
        case .adaptive: "figure.wave"
        case .noiseCancellation: "wave.3.left"
        }
    }

    fileprivate var halValue: UInt32? {
        switch self {
        case .off: 1
        case .noiseCancellation: 2
        case .transparency: 3
        case .adaptive: 4
        }
    }

    fileprivate init?(halValue: UInt32) {
        switch halValue {
        case 1: self = .off
        case 2: self = .noiseCancellation
        case 3: self = .transparency
        case 4: self = .adaptive
        default: return nil
        }
    }
}

struct HeadphoneAccessoryState: Equatable, Sendable {
    var listeningMode: HeadphoneListeningMode?
    var supportedListeningModes: [HeadphoneListeningMode]
    var canControlListeningMode: Bool

    static let empty = HeadphoneAccessoryState(
        listeningMode: nil,
        supportedListeningModes: [],
        canControlListeningMode: false
    )
}

enum BluetoothListeningMode {
    private static let listeningModeProperty: AudioObjectPropertySelector = 0x6C73_746D // lstm
    private static let listeningModeSupportProperty: AudioObjectPropertySelector = 0x6C73_6D73 // lsms
    private static let supportMask: UInt32 = 0b111

    static func accessoryState(defaultOutputUID: String?, defaultOutputName: String?) -> HeadphoneAccessoryState {
        guard let deviceID = controlDeviceID(matchingUID: defaultOutputUID, matchingName: defaultOutputName) else {
            return .empty
        }
        guard CoreAudioProperty.isBluetoothOutput(deviceID) else { return .empty }

        let canControl = CoreAudioProperty.isPropertySettable(
            deviceID,
            listeningModeProperty,
            scope: kAudioObjectPropertyScopeGlobal,
            element: kAudioObjectPropertyElementMain
        )
        let supported = supportedModes(on: deviceID, includeOff: canControl)
        let current = currentMode(on: deviceID)
        return HeadphoneAccessoryState(
            listeningMode: current,
            supportedListeningModes: supported,
            canControlListeningMode: canControl && !supported.isEmpty
        )
    }

    static func setMode(
        _ mode: HeadphoneListeningMode,
        defaultOutputUID: String?,
        defaultOutputName: String?
    ) -> Bool {
        guard let raw = mode.halValue,
              let deviceID = controlDeviceID(matchingUID: defaultOutputUID, matchingName: defaultOutputName)
        else { return false }
        return CoreAudioProperty.setUInt32(
            deviceID,
            listeningModeProperty,
            value: raw,
            scope: kAudioObjectPropertyScopeGlobal,
            element: kAudioObjectPropertyElementMain
        )
    }

    static func controlDeviceID(matchingUID uid: String?, matchingName name: String?) -> AudioObjectID? {
        let candidates = bluetoothControlCandidates()
        if let uid, let match = candidates.first(where: { deviceUID($0.deviceID) == uid }) {
            return match.deviceID
        }
        if let name, let match = candidates.first(where: { deviceName($0.deviceID) == name }) {
            return match.deviceID
        }
        return nil
    }

    private struct ControlCandidate {
        var deviceID: AudioObjectID
        var hasOutput: Bool
    }

    private static func bluetoothControlCandidates() -> [ControlCandidate] {
        CoreAudioProperty.objectList(
            objectID: CoreAudioProperty.system,
            selector: kAudioHardwarePropertyDevices
        ).compactMap { deviceID in
            guard CoreAudioProperty.isBluetoothOutput(deviceID) else { return nil }
            guard CoreAudioProperty.hasProperty(
                deviceID,
                listeningModeProperty,
                scope: kAudioObjectPropertyScopeGlobal,
                element: kAudioObjectPropertyElementMain
            ) else { return nil }
            let hasOutput = CoreAudioProperty.outputStreamCount(deviceID) > 0
            return ControlCandidate(deviceID: deviceID, hasOutput: hasOutput)
        }
        .sorted { lhs, rhs in
            if lhs.hasOutput != rhs.hasOutput { return lhs.hasOutput && !rhs.hasOutput }
            return lhs.deviceID < rhs.deviceID
        }
    }

    private static func currentMode(on deviceID: AudioObjectID) -> HeadphoneListeningMode? {
        guard let raw = CoreAudioProperty.uint32(
            deviceID,
            listeningModeProperty,
            scope: kAudioObjectPropertyScopeGlobal,
            element: kAudioObjectPropertyElementMain
        ) else { return nil }
        return HeadphoneListeningMode(halValue: raw)
    }

    static func supportedModes(fromSupportMask rawMask: UInt32, includeOff: Bool) -> [HeadphoneListeningMode] {
        let mask = rawMask & supportMask
        var modes: [HeadphoneListeningMode] = []
        if includeOff { modes.append(.off) }
        if mask & 0b001 != 0 { modes.append(.noiseCancellation) }
        if mask & 0b010 != 0 { modes.append(.transparency) }
        if mask & 0b100 != 0 { modes.append(.adaptive) }
        return modes
    }

    private static func supportedModes(on deviceID: AudioObjectID, includeOff: Bool) -> [HeadphoneListeningMode] {
        let raw = CoreAudioProperty.uint32(
            deviceID,
            listeningModeSupportProperty,
            scope: kAudioObjectPropertyScopeGlobal,
            element: kAudioObjectPropertyElementMain
        ) ?? supportMask
        return supportedModes(fromSupportMask: raw, includeOff: includeOff)
    }

    private static func deviceUID(_ deviceID: AudioObjectID) -> String? {
        CoreAudioProperty.string(deviceID, kAudioDevicePropertyDeviceUID)
    }

    private static func deviceName(_ deviceID: AudioObjectID) -> String? {
        CoreAudioProperty.string(deviceID, kAudioDevicePropertyDeviceNameCFString)
    }

    static var listeningModePropertySelector: AudioObjectPropertySelector { listeningModeProperty }
}