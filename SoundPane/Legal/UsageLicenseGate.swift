import Foundation

/// One-time acceptance required because Soundpane can boost per-app gain above 100%.
enum UsageLicenseGate {
    static let acceptedNotification = Notification.Name("com.laszlo-farkas.soundpane.usageLicenseAccepted")

    /// Bump when terms change so existing users must accept again.
    static let currentTermsVersion = "2025-11-25"

    private static let acceptanceKey = "com.laszlo-farkas.soundpane.usageLicenseAcceptedVersion"

    static var isAccepted: Bool {
        UserDefaults.standard.string(forKey: acceptanceKey) == currentTermsVersion
    }

    static func accept() {
        UserDefaults.standard.set(currentTermsVersion, forKey: acceptanceKey)
        NotificationCenter.default.post(name: acceptedNotification, object: nil)
    }

    #if DEBUG
    static func resetForTesting() {
        UserDefaults.standard.removeObject(forKey: acceptanceKey)
    }
    #endif
}