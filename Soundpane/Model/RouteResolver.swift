import Foundation

struct RouteResolution: Equatable, Sendable {
    var shouldIntercept: Bool
    var gain: Float
    var outputDeviceUID: String?
    var fallbackNote: String?
}

enum RouteResolver {
    /// Full volume, unmuted, and system output stay on the normal mix unless `tapPassthroughWhileActive`.
    /// A missing chosen device falls back to the current system output and the saved UID is left untouched.
    static func resolve(
        setting: AppAudioSetting,
        devices: [OutputDeviceSnapshot],
        defaultOutputUID: String?,
        isOutputAvailable: ((String) -> Bool)? = nil,
        tapPassthroughWhileActive: Bool = false
    ) -> RouteResolution {
        let gain = setting.gain
        if setting.isPassthrough, !tapPassthroughWhileActive {
            return RouteResolution(shouldIntercept: false, gain: 1, outputDeviceUID: nil, fallbackNote: nil)
        }

        if let wanted = setting.outputDeviceUID {
            if devices.contains(where: { $0.uid == wanted }) || isOutputAvailable?(wanted) == true {
                return RouteResolution(shouldIntercept: true, gain: gain, outputDeviceUID: wanted, fallbackNote: nil)
            }
            guard let fallback = availableUID(preferred: defaultOutputUID, devices: devices) else {
                return RouteResolution(
                    shouldIntercept: false,
                    gain: gain,
                    outputDeviceUID: nil,
                    fallbackNote: "No output device is available."
                )
            }
            let name = setting.outputDeviceName ?? "the chosen device"
            return RouteResolution(
                shouldIntercept: true,
                gain: gain,
                outputDeviceUID: fallback,
                fallbackNote: fallbackNote(fallback: fallback, missingName: name, devices: devices, defaultOutputUID: defaultOutputUID)
            )
        }

        guard let fallback = availableUID(preferred: defaultOutputUID, devices: devices) else {
            return RouteResolution(
                shouldIntercept: false,
                gain: gain,
                outputDeviceUID: nil,
                fallbackNote: "No output device is available."
            )
        }
        return RouteResolution(shouldIntercept: true, gain: gain, outputDeviceUID: fallback, fallbackNote: nil)
    }

    private static func availableUID(preferred: String?, devices: [OutputDeviceSnapshot]) -> String? {
        if let preferred, devices.contains(where: { $0.uid == preferred }) {
            return preferred
        }
        return devices.first?.uid
    }

    /// The preferred UID is the real system output. Anything else is a named device, not "system output".
    /// What the output menu should display: reflects the live route while a saved device is away.
    static func pickerSelection(
        setting: AppAudioSetting,
        devices: [OutputDeviceSnapshot],
        resolution: RouteResolution
    ) -> String {
        guard let saved = setting.outputDeviceUID else { return "" }
        if devices.contains(where: { $0.uid == saved }) {
            return saved
        }
        return resolution.outputDeviceUID ?? ""
    }

    private static func fallbackNote(
        fallback: String,
        missingName: String,
        devices: [OutputDeviceSnapshot],
        defaultOutputUID: String?
    ) -> String {
        if fallback == defaultOutputUID {
            return "Using system output until \(missingName) returns."
        }
        let deviceName = devices.first(where: { $0.uid == fallback })?.name ?? "another device"
        return "Using \(deviceName) until \(missingName) returns."
    }
}
