import Foundation

enum SoundpaneIdentity {
    static let bundleID = "com.laszlo-farkas.soundpane"
    /// Private aggregate devices created by the engine use this UID prefix so they never appear as routing targets.
    static let aggregateUIDPrefix = "com.laszlo-farkas.soundpane."
}

struct ProcessSnapshot: Equatable, Sendable {
    var processObjectID: UInt32
    var pid: Int32
    var bundleID: String?
    var displayName: String
    var executableName: String
    var isProducingAudio: Bool
    var isUsingAudioInput: Bool = false
    /// Bundle ID of the app responsible for this process, when it is a helper or a WebKit child.
    var responsibleBundleID: String?

    init(
        processObjectID: UInt32,
        pid: Int32,
        bundleID: String?,
        displayName: String,
        executableName: String,
        isProducingAudio: Bool,
        responsibleBundleID: String? = nil,
        isUsingAudioInput: Bool = false
    ) {
        self.processObjectID = processObjectID
        self.pid = pid
        self.bundleID = bundleID
        self.displayName = displayName
        self.executableName = executableName
        self.isProducingAudio = isProducingAudio
        self.isUsingAudioInput = isUsingAudioInput
        self.responsibleBundleID = responsibleBundleID
    }
}

struct OutputDeviceSnapshot: Equatable, Identifiable, Sendable {
    var uid: String
    var name: String
    var isBluetooth: Bool = false
    var isVirtual: Bool = false
    var id: String { uid }
}

struct OutputDeviceControlState: Equatable, Identifiable, Sendable {
    var uid: String
    var name: String
    var isBluetooth: Bool
    var isVirtual: Bool
    var isSystemDefault: Bool
    var volume: Double
    var isMuted: Bool
    var canControlVolume: Bool
    var headphoneAccessory: HeadphoneAccessoryState
    var id: String { uid }
}

struct AppAudioSetting: Codable, Equatable, Sendable {
    var volume: Double
    var isMuted: Bool
    /// Nil follows the system output device.
    var outputDeviceUID: String?
    var outputDeviceName: String?

    /// Per-app tap gain; system output device volume stays 0...1.
    static let maxVolume: Double = 2
    static let passthrough = AppAudioSetting(volume: 1, isMuted: false, outputDeviceUID: nil, outputDeviceName: nil)

    init(volume: Double, isMuted: Bool, outputDeviceUID: String?, outputDeviceName: String?) {
        self.volume = Self.clamp(volume)
        self.isMuted = isMuted
        let trimmedUID = outputDeviceUID?.trimmingCharacters(in: .whitespacesAndNewlines)
        self.outputDeviceUID = (trimmedUID?.isEmpty == false) ? trimmedUID : nil
        let trimmedName = outputDeviceName?.trimmingCharacters(in: .whitespacesAndNewlines)
        self.outputDeviceName = self.outputDeviceUID == nil || trimmedName?.isEmpty != false ? nil : trimmedName
    }

    var isPassthrough: Bool {
        !isMuted && outputDeviceUID == nil && volume == 1
    }

    var gain: Float {
        isMuted ? 0 : Float(volume)
    }

    var percent: Int {
        Int((volume * 100).rounded())
    }

    private enum CodingKeys: String, CodingKey {
        case volume
        case isMuted
        case outputDeviceUID
        case outputDeviceName
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let volume = try container.decodeIfPresent(Double.self, forKey: .volume) ?? 1
        let isMuted = try container.decodeIfPresent(Bool.self, forKey: .isMuted) ?? false
        let uid = try container.decodeIfPresent(String.self, forKey: .outputDeviceUID)
        let name = try container.decodeIfPresent(String.self, forKey: .outputDeviceName)
        self.init(volume: volume, isMuted: isMuted, outputDeviceUID: uid, outputDeviceName: name)
    }

    private static func clamp(_ value: Double) -> Double {
        guard value.isFinite else { return 1 }
        let unit = min(maxVolume, max(0, value))
        return (unit * 1000).rounded() / 1000
    }
}

struct RouteRequest: Equatable, Sendable {
    var bundleID: String
    var processObjectIDs: [UInt32]
    var gain: Float
    var outputDeviceUID: String
}

struct PinnedApp: Codable, Equatable, Sendable {
    var bundleID: String
    var displayName: String
}

struct AppRowState: Equatable, Identifiable, Sendable {
    var bundleID: String
    var displayName: String
    var pid: Int32
    var isProducingAudio: Bool
    var isAwaitingAudio: Bool
    var isPinned: Bool
    var setting: AppAudioSetting
    /// Picker tag: saved output when present, otherwise the device actually in use (`""` = System Output).
    var outputPickerSelection: String
    var fallbackNote: String?
    var id: String { bundleID }
}

struct InputActivity: Equatable, Identifiable {
    let id: String
    let name: String
}
