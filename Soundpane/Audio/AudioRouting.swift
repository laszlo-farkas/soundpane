import Foundation

protocol AudioRoutingEngine: AnyObject {
    var onDevicePropertiesChanged: (() -> Void)? { get set }
    /// Bundle IDs whose tap reached `AudioDeviceStart`. The caller retries the rest.
    func sync(routes: [RouteRequest]) -> Set<String>
    func suspendAll()
    func shutdown()
    var statusMessage: String? { get }
    func meterLevels() -> [String: Float]
    /// Peak live level per output UID across routed (tapped) apps.
    func outputMeterLevels() -> [String: Float]
}

struct SystemOutputState: Equatable, Sendable {
    var volume: Double
    var isMuted: Bool
    var outputDeviceUID: String?
    var outputDeviceName: String?
    var canControlVolume: Bool
    var isBluetoothOutput: Bool = false
}

protocol SystemAudioProviding: AnyObject {
    func start(onChange: @escaping () -> Void)
    func stop()
    func processes() -> [ProcessSnapshot]
    func outputDevices() -> [OutputDeviceSnapshot]
    func outputDeviceIsAvailable(uid: String) -> Bool
    func defaultOutputUID() -> String?
    func systemOutputState() -> SystemOutputState
    func setSystemVolume(_ volume: Double) -> Bool
    func setSystemMuted(_ isMuted: Bool) -> Bool
    func setDefaultOutputDevice(uid: String) -> Bool
    func outputDeviceControls(for devices: [OutputDeviceSnapshot], defaultOutputUID: String?) -> [OutputDeviceControlState]
    func setOutputDeviceVolume(uid: String, volume: Double) -> Bool
    func setOutputDeviceMuted(uid: String, isMuted: Bool) -> Bool
    func setHeadphoneListeningMode(_ mode: HeadphoneListeningMode, deviceUID: String) -> Bool
    func observeSleep(willSleep: @escaping () -> Void, didWake: @escaping () -> Void)
}
