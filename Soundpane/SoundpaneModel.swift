import Combine
import Foundation

@MainActor
final class SoundpaneModel: ObservableObject {
    @Published private(set) var rows: [AppRowState] = []
    @Published private(set) var devices: [OutputDeviceSnapshot] = []
    @Published private(set) var systemOutput = SystemOutputState(
        volume: 1,
        isMuted: false,
        outputDeviceUID: nil,
        outputDeviceName: nil,
        canControlVolume: false
    )
    @Published private(set) var outputDeviceControls: [OutputDeviceControlState] = []
    @Published private(set) var statusMessage: String?
    @Published private(set) var hasCustomSettings = false
    @Published private(set) var pinnedApps: [PinnedApp] = []
    @Published private(set) var appMeterLevels: [String: Double] = [:]
    @Published private(set) var outputMeterLevels: [String: Double] = [:]
    @Published var isAddingApp = false

    let updates = UpdateCoordinator()

    private let session: AudioSessionModel
    private let store: SettingsStore
    private let engine: AudioRoutingEngine
    private let system: SystemAudioProviding
    private let now: () -> Date
    private var lastSaved: [String: AppAudioSetting]
    private var lastSavedPins: [PinnedApp]
    private var lastApplied: [RouteRequest] = []
    private var isShutdown = false
    private var sleeping = false
    private var forceEngineSync = false
    private var lastPublishedDefaultOutputUID: String?

    init(
        store: SettingsStore,
        engine: AudioRoutingEngine,
        system: SystemAudioProviding,
        now: @escaping () -> Date = Date.init,
        recentWindow: TimeInterval = AudioSessionModel.defaultRecentWindow
    ) {
        let loaded = store.load()
        let pins = store.loadPinned()
        self.store = store
        self.engine = engine
        self.system = system
        self.now = now
        self.session = AudioSessionModel(settings: loaded, pinnedApps: pins, recentWindow: recentWindow)
        self.lastSaved = session.settings
        self.lastSavedPins = pins
        engine.onDevicePropertiesChanged = { [weak self] in
            Self.onMain {
                guard let self, !self.sleeping, !self.isShutdown else { return }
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

    var addAppCandidates: [IdleAppSnapshot] {
        let pinned = Set(session.pinnedApps.map(\.bundleID))
        return InstalledAudioAppCatalog.discover().filter { !pinned.contains($0.bundleID) }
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
        guard UsageLicenseGate.isAccepted || volume <= 1.0 else { return }
        session.setVolume(bundleID: bundleID, volume: volume)
        forceEngineSync = true
        publish()
    }

    func setMuted(bundleID: String, isMuted: Bool) {
        session.setMuted(bundleID: bundleID, isMuted: isMuted)
        forceEngineSync = true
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

    func setSystemVolume(_ volume: Double) {
        guard system.setSystemVolume(volume) else { return }
        refreshOutputControls()
    }

    func setSystemMuted(_ isMuted: Bool) {
        guard system.setSystemMuted(isMuted) else { return }
        refreshOutputControls()
    }

    func setSystemOutputDevice(uid: String) {
        guard !uid.isEmpty else { return }
        if system.setDefaultOutputDevice(uid: uid) {
            refresh()
        }
    }

    func setOutputDeviceVolume(uid: String, volume: Double) {
        guard system.setOutputDeviceVolume(uid: uid, volume: volume) else { return }
        refreshOutputControls()
    }

    func setOutputDeviceMuted(uid: String, isMuted: Bool) {
        guard system.setOutputDeviceMuted(uid: uid, isMuted: isMuted) else { return }
        refreshOutputControls()
    }

    func setListedOutputVolume(uid: String, volume: Double) {
        if uid == system.defaultOutputUID() {
            setSystemVolume(volume)
        } else {
            setOutputDeviceVolume(uid: uid, volume: volume)
        }
    }

    func setListedOutputMuted(uid: String, isMuted: Bool) {
        if uid == system.defaultOutputUID() {
            setSystemMuted(isMuted)
        } else {
            setOutputDeviceMuted(uid: uid, isMuted: isMuted)
        }
    }

    func setHeadphoneListeningMode(_ mode: HeadphoneListeningMode, deviceUID: String) {
        guard system.setHeadphoneListeningMode(mode, deviceUID: deviceUID) else { return }
        refreshOutputControls()
    }

    private func refreshOutputControls() {
        let defaultUID = system.defaultOutputUID()
        outputDeviceControls = system.outputDeviceControls(defaultOutputUID: defaultUID)
        systemOutput = system.systemOutputState()
    }

    func addPinnedApp(_ app: IdleAppSnapshot) {
        session.pinApp(PinnedApp(bundleID: app.bundleID, displayName: app.displayName))
        isAddingApp = false
        publish()
    }

    func removePinnedApp(bundleID: String) {
        session.unpinApp(bundleID: bundleID)
        publish()
    }

    func movePinnedApps(from source: IndexSet, to destination: Int) {
        session.movePinnedApps(from: source, to: destination)
        publish()
    }

    var launchAtLogin: Bool {
        LaunchAtLogin.isEnabled
    }

    func setLaunchAtLogin(_ enabled: Bool) {
        do {
            _ = try LaunchAtLogin.setEnabled(enabled)
        } catch {
            statusMessage = "Could not update login item."
        }
    }

    func requestAddApp() {
        isAddingApp = true
    }

    func refresh() {
        guard !isShutdown, !sleeping else { return }
        session.ingest(system.processes(), now: now())
        publish()
    }

    func refreshMeterLevels() {
        guard !isShutdown else { return }
        let levels = engine.meterLevels().mapValues { Double($0) }
        let outputs = engine.outputMeterLevels().mapValues { Double($0) }
        guard levels != appMeterLevels || outputs != outputMeterLevels else { return }
        appMeterLevels = levels
        outputMeterLevels = outputs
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
        refreshOutputControls()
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
        lastPublishedDefaultOutputUID = defaultUID
        devices = deviceList
        systemOutput = system.systemOutputState()
        outputDeviceControls = system.outputDeviceControls(defaultOutputUID: defaultUID)
        rows = session.rows(devices: deviceList, defaultOutputUID: defaultUID, now: moment)
        pinnedApps = session.pinnedApps
        hasCustomSettings = !session.settings.isEmpty
        if session.settings != lastSaved {
            store.save(session.settings)
            lastSaved = session.settings
        }
        if session.pinnedApps != lastSavedPins {
            store.savePinned(session.pinnedApps)
            lastSavedPins = session.pinnedApps
        }
        let routes = session.routes(
            devices: deviceList,
            defaultOutputUID: defaultUID,
            now: moment,
            isOutputAvailable: { [system] uid in system.outputDeviceIsAvailable(uid: uid) }
        )
        if forceEngineSync || routes != lastApplied {
            let started = engine.sync(routes: routes)
            lastApplied = routes.filter { started.contains($0.bundleID) }
            forceEngineSync = false
        }
        statusMessage = engine.statusMessage
    }

}