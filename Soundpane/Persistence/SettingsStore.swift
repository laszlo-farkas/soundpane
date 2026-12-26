import Foundation

protocol KeyValueStoring: AnyObject {
    func data(forKey key: String) -> Data?
    func setData(_ data: Data?, forKey key: String)
}

final class UserDefaultsStore: KeyValueStoring {
    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    func data(forKey key: String) -> Data? {
        defaults.data(forKey: key)
    }

    func setData(_ data: Data?, forKey key: String) {
        defaults.set(data, forKey: key)
    }
}

final class MemoryStore: KeyValueStoring {
    private var values: [String: Data] = [:]

    func data(forKey key: String) -> Data? {
        values[key]
    }

    func setData(_ data: Data?, forKey key: String) {
        if let data {
            values[key] = data
        } else {
            values.removeValue(forKey: key)
        }
    }
}

final class SettingsStore {
    static let storageKey = "appAudioSettings"
    static let pinnedAppsKey = "pinnedApps"
    static let customizationKey = "mixerCustomization.v1"

    private let storage: KeyValueStoring
    private let key: String
    private let pinnedKey: String

    init(
        storage: KeyValueStoring = UserDefaultsStore(),
        key: String = SettingsStore.storageKey,
        pinnedKey: String = SettingsStore.pinnedAppsKey
    ) {
        self.storage = storage
        self.key = key
        self.pinnedKey = pinnedKey
    }

    func loadCustomization() -> MixerCustomization {
        guard let data = storage.data(forKey: Self.customizationKey),
              let preferences = try? JSONDecoder().decode(MixerCustomization.self, from: data) else {
            return MixerCustomization()
        }
        // Bad or empty persisted identifiers must never select hardware.
        var sanitized = preferences
        sanitized.hiddenInputs = sanitized.hiddenInputs.filter { !$0.key.isEmpty }
        sanitized.hiddenOutputs = sanitized.hiddenOutputs.filter { !$0.key.isEmpty }
        for direction in AudioDeviceDirection.allCases {
            if sanitized.preferred(direction)?.uid.isEmpty == true {
                sanitized.setPreferred(nil, direction: direction)
            }
        }
        return sanitized
    }

    func saveCustomization(_ preferences: MixerCustomization) {
        guard let data = try? JSONEncoder().encode(preferences) else { return }
        storage.setData(data, forKey: Self.customizationKey)
    }

    func loadPinned() -> [PinnedApp] {
        guard let data = storage.data(forKey: pinnedKey),
              let pins = try? JSONDecoder().decode([PinnedApp].self, from: data) else {
            return []
        }
        return pins
    }

    func savePinned(_ pinned: [PinnedApp]) {
        guard let data = try? JSONEncoder().encode(pinned) else { return }
        storage.setData(data, forKey: pinnedKey)
    }

    func load() -> [String: AppAudioSetting] {
        guard let data = storage.data(forKey: key),
              let raw = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return [:]
        }
        let decoder = JSONDecoder()
        var loaded: [String: AppAudioSetting] = [:]
        for (bundleID, value) in raw {
            guard JSONSerialization.isValidJSONObject(value),
                  let entry = try? JSONSerialization.data(withJSONObject: value),
                  let setting = try? decoder.decode(AppAudioSetting.self, from: entry),
                  !setting.isPassthrough else {
                continue
            }
            loaded[bundleID] = setting
        }
        return loaded
    }

    func save(_ settings: [String: AppAudioSetting]) {
        let stored = settings.filter { !$0.value.isPassthrough }
        let object = Dictionary(uniqueKeysWithValues: stored.map { ($0.key, jsonObject($0.value)) })
        guard JSONSerialization.isValidJSONObject(object),
              let data = try? JSONSerialization.data(withJSONObject: object, options: [.sortedKeys]) else {
            return
        }
        storage.setData(data, forKey: key)
    }

    private func jsonObject(_ setting: AppAudioSetting) -> [String: Any] {
        var object: [String: Any] = [
            "volume": setting.volume,
            "isMuted": setting.isMuted,
        ]
        if let uid = setting.outputDeviceUID {
            object["outputDeviceUID"] = uid
        }
        if let name = setting.outputDeviceName {
            object["outputDeviceName"] = name
        }
        return object
    }
}
