import Combine
import Foundation

@MainActor
final class SoundPaneModel: ObservableObject {
    @Published private(set) var rows: [AppRowState] = []
    @Published private(set) var devices: [OutputDeviceSnapshot] = []
    @Published private(set) var statusMessage: String?
    @Published private(set) var hasCustomSettings = false

    private let session: AudioSessionModel
    private let store: SettingsStore
    private let engine: AudioRoutingEngine
    private let system: SystemAudioProviding
    private let now: () -> Date
    private var lastSaved: [String: AppAudioSetting]
    private var lastApplied: [RouteRequest] = []
    private var isShutdown = false
    private var sleeping = false
    private var forceEngineSync = false

    init(
        store: SettingsStore,
        engine: AudioRoutingEngine,
        system: SystemAudioProviding,
        now: @escaping () -> Date = Date.init,
        recentWindow: TimeInterval = AudioSessionModel.defaultRecentWindow
    ) {
        let loaded = store.load()
        self.store = store
        self.engine = engine
        self.system = system
        self.now = now
        self.session = AudioSessionModel(settings: loaded, recentWindow: recentWindow)
        self.lastSaved = session.settings
        engine.onDevicePropertiesChanged = { [weak self] in
            Self.onMain {
                guard let self, !self.sleeping, !self.isShutdown else { return }
                self.forceEngineSync = true
                self.refresh()
            }
        }
        system.observeSleep(
            willSleep: { [weak self] in Self.onMain { self?.handleSleep() } },
            didWake: { [weak self] in Self.onMain { self?.handleWake() } }
        )
        system.start { [weak self] in
            Self.onMain { self?.refresh() }
        }
        refresh()
    }

    private static func onMain(_ body: @escaping @MainActor () -> Void) {
        let work = {
            MainActor.assumeIsolated {
                body()
            }
        }
        if Thread.isMainThread {
            work()
        } else {
            DispatchQueue.main.async(execute: work)
        }
    }

    func setVolume(bundleID: String, volume: Double) {
        session.setVolume(bundleID: bundleID, volume: volume)
        publish()
    }

    func setMuted(bundleID: String, isMuted: Bool) {
        session.setMuted(bundleID: bundleID, isMuted: isMuted)
        publish()
    }

    func setOutputDevice(bundleID: String, uid: String?, name: String?) {
        session.setOutputDevice(bundleID: bundleID, uid: uid, name: name)
        publish()
    }

    func resetAll() {
        session.resetAll()
        publish()
    }

    func refresh() {
        guard !isShutdown, !sleeping else { return }
        session.ingest(system.processes(), now: now())
        publish()
    }

    func handleSleep() {
        guard !isShutdown else { return }
        sleeping = true
        engine.suspendAll()
        lastApplied = []
    }

    func handleWake() {
        guard !isShutdown else { return }
        sleeping = false
        forceEngineSync = true
        refresh()
    }

    func shutdown() {
        guard !isShutdown else { return }
        isShutdown = true
        system.stop()
        engine.shutdown()
        lastApplied = []
    }

    private func publish() {
        guard !sleeping else { return }
        let moment = now()
        let deviceList = system.outputDevices()
        let defaultUID = system.defaultOutputUID()
        devices = deviceList
        rows = session.rows(devices: deviceList, defaultOutputUID: defaultUID, now: moment)
        hasCustomSettings = !session.settings.isEmpty
        if session.settings != lastSaved {
            store.save(session.settings)
            lastSaved = session.settings
        }
        let routes = session.routes(devices: deviceList, defaultOutputUID: defaultUID)
        if forceEngineSync || routes != lastApplied {
            let started = engine.sync(routes: routes)
            lastApplied = routes.filter { started.contains($0.bundleID) }
            forceEngineSync = false
        }
        statusMessage = engine.statusMessage
    }
}
