import Foundation

enum BuildInfo {
    static var marketingVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "—"
    }

    static var buildNumber: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "—"
    }

    static var bundleIdentifier: String {
        Bundle.main.bundleIdentifier ?? "—"
    }

    static var humanCopyright: String? {
        Bundle.main.object(forInfoDictionaryKey: "NSHumanReadableCopyright") as? String
    }

    static var versionLabel: String {
        "Version \(marketingVersion) (\(buildNumber))"
    }

    static var debugStamp: String? {
        #if DEBUG
        guard let url = Bundle.main.executableURL,
              let modified = try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate
        else {
            return nil
        }
        let formatter = DateFormatter()
        formatter.dateStyle = .none
        formatter.timeStyle = .short
        return formatter.string(from: modified)
        #else
        return nil
        #endif
    }
}