import Foundation

/// Last audible software volume per output UID, used when unmuting after volume hit zero (common on Bluetooth after sleep).
enum OutputVolumeRecall {
    private static let key = "outputVolumeRecall"
    private static let minimumAudible: Double = 0.05

    static func remember(uid: String, volume: Double) {
        guard !uid.isEmpty, volume > 0.000_1 else { return }
        var map = load()
        map[uid] = min(1, max(0, volume))
        save(map)
    }

    static func volume(uid: String) -> Double? {
        guard let value = load()[uid], value > 0.000_1 else { return nil }
        return value
    }

    static func restoreTarget(uid: String, current: Double) -> Double {
        if current > 0.000_1 { return min(1, current) }
        return volume(uid: uid) ?? minimumAudible
    }

    private static func load() -> [String: Double] {
        guard let data = UserDefaults.standard.data(forKey: key),
              let decoded = try? JSONDecoder().decode([String: Double].self, from: data)
        else {
            return [:]
        }
        return decoded
    }

    private static func save(_ map: [String: Double]) {
        guard let data = try? JSONEncoder().encode(map) else { return }
        UserDefaults.standard.set(data, forKey: key)
    }
}