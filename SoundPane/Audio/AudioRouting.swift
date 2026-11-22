import Foundation

protocol AudioRoutingEngine: AnyObject {
    var onDevicePropertiesChanged: (() -> Void)? { get set }
    /// Bundle IDs whose tap reached `AudioDeviceStart`. The caller retries the rest.
    func sync(routes: [RouteRequest]) -> Set<String>
    func suspendAll()
    func shutdown()
    var statusMessage: String? { get }
}

protocol SystemAudioProviding: AnyObject {
    func start(onChange: @escaping () -> Void)
    func stop()
    func processes() -> [ProcessSnapshot]
    func outputDevices() -> [OutputDeviceSnapshot]
    func defaultOutputUID() -> String?
    func observeSleep(willSleep: @escaping () -> Void, didWake: @escaping () -> Void)
}
