import AVFoundation
import Combine
import Foundation
import os
import ServiceManagement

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
    @Published private(set) var inputDevices: [InputDeviceSnapshot] = []
    @Published private(set) var inputSelectionMessage: String?
    @Published private(set) var inputActivity: [InputActivity] = []
    @Published private(set) var inputMeterLevels: [String: Double] = [:]
    @Published private(set) var inputMeterMessage: String?
    private let inputMeters = InputMeterBank()
    private var mixerVisible = false
    private var inputSectionVisible = false
    private var inputMeterEpoch: UUID?
    private var inputMeterReadPending = false
    private var microphoneRequestPending = false
    private var microphoneRequestedThisLaunch = false

    @Published private(set) var outputDeviceControls: [OutputDeviceControlState] = []
    @Published private(set) var statusMessage: String?
    @Published private(set) var hasCustomSettings = false
    @Published private(set) var pinnedApps: [PinnedApp] = []
    @Published private(set) var appMeterLevels: [String: Double] = [:]
    @Published private(set) var outputMeterLevels: [String: Double] = [:]
    @Published var isAddingApp = false
    @Published private(set) var loginItemEnabled: Bool?
    @Published private(set) var loginItemBusy = false
    @Published private(set) var loginItemMessage: String?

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
    // Production gives the monitor and routing engine this same serial queue.
    // Nil is used by in-memory model tests with synchronous providers.
    private let audioQueue: DispatchQueue?
    private let loginQueue = DispatchQueue(label: "soundpane.login-item", qos: .userInitiated)
    private let loginItem: LaunchAtLogin.Service
    private nonisolated static let logger = Logger(subsystem: SoundpaneIdentity.bundleID, category: "responsiveness")
    private var audioGeneration: UInt64 = 0
    private var snapshot: AudioSnapshot?
    private var refreshRunning = false
    private var refreshPending = false
    private var routeSyncRunning = false
    private var routeSyncPending = false
    private var meterReadRunning = false

    private struct AudioSnapshot {
        var processes: [ProcessSnapshot]
        var devices: [OutputDeviceSnapshot]
        var systemOutput: SystemOutputState
        var inputDevices: [InputDeviceSnapshot]
        var outputControls: [OutputDeviceControlState]
        var additionallyAvailableOutputs: Set<String>
    }

    private typealias HardwareChange = (SystemAudioProviding) -> Bool
    private typealias HardwareCompletion = (Bool) -> Void
    private var pendingHardwareChanges: [(String?, HardwareChange, HardwareCompletion?)] = []
    private var hardwareChangeRunning = false

    init(
        store: SettingsStore,
        engine: AudioRoutingEngine,
        system: SystemAudioProviding,
        audioQueue: DispatchQueue? = nil,
        loginItem: LaunchAtLogin.Service = .system,
        now: @escaping () -> Date = Date.init,
        recentWindow: TimeInterval = AudioSessionModel.defaultRecentWindow
    ) {
        let loaded = store.load()
        let pins = store.loadPinned()
        self.store = store
        self.engine = engine
        self.system = system
        self.audioQueue = audioQueue
        self.loginItem = loginItem
        self.now = now
        self.session = AudioSessionModel(settings: loaded, pinnedApps: pins, recentWindow: recentWindow)
        self.lastSaved = session.settings
        self.lastSavedPins = pins
        runAudio({ [weak self] in
            engine.onDevicePropertiesChanged = { [weak self] in
                Self.onMain { self?.refresh() }
            }
            system.observeSleep(
                willSleep: { [weak self] in Self.onMain { self?.handleSleep() } },
                didWake: { [weak self] in Self.onMain { self?.handleWake() } }
            )
            system.start { [weak self] in Self.onMain { self?.refresh() } }
        }) { _ in }
        refresh()
    }

    var addAppCandidates: [IdleAppSnapshot] {
        let pinned = Set(session.pinnedApps.map(\.bundleID))
        return InstalledAudioAppCatalog.discover().filter { !pinned.contains($0.bundleID) }
    }

    private nonisolated static func onMain(_ body: @escaping @MainActor () -> Void) {
        let work = {
            MainActor.assumeIsolated {
                body()
            }
        }
        if Thread.isMainThread {
            work()
        } else {
            DispatchQueue.main.async(execute: DispatchWorkItem(block: work))
        }
    }

    func setMixerVisible(_ visible: Bool, inputSectionVisible: Bool? = nil) {
        mixerVisible = visible
        if let inputSectionVisible { self.inputSectionVisible = inputSectionVisible }
        reconcileInputMeters()
    }

    func setInputSectionVisible(_ visible: Bool) {
        inputSectionVisible = visible
        reconcileInputMeters()
    }

    private func reconcileInputMeters() {
        guard mixerVisible, inputSectionVisible, !sleeping, !isShutdown, !inputDevices.isEmpty else {
            stopInputMeters()
            if inputMeterMessage != nil { inputMeterMessage = nil }
            return
        }
        switch AVCaptureDevice.authorizationStatus(for: .audio) {
        case .authorized:
            if inputMeterMessage != nil { inputMeterMessage = nil }
            if inputMeterEpoch == nil { inputMeterEpoch = UUID() }
            let uids = Set(inputDevices.map(\.uid))
            if !Set(inputMeterLevels.keys).isSubset(of: uids) {
                inputMeterLevels = inputMeterLevels.filter { uids.contains($0.key) }
            }
            inputMeters.setVisible(epoch: inputMeterEpoch, uids: uids)
        case .notDetermined:
            stopInputMeters()
            guard !microphoneRequestedThisLaunch, !microphoneRequestPending else { return }
            microphoneRequestPending = true
            microphoneRequestedThisLaunch = true
            Task { [weak self] in
                _ = await AVCaptureDevice.requestAccess(for: .audio)
                guard let self else { return }
                self.microphoneRequestPending = false
                self.reconcileInputMeters()
            }
        default:
            stopInputMeters()
            let message = "Turn on Soundpane under Privacy & Security → Microphone to see live levels."
            if inputMeterMessage != message { inputMeterMessage = message }
        }
    }

    private func stopInputMeters() {
        guard inputMeterEpoch != nil else { return }
        inputMeterEpoch = nil
        inputMeterLevels = [:]
        inputMeters.setVisible(epoch: nil, uids: [])
    }

    private func refreshInputMeters() {
        guard let epoch = inputMeterEpoch, !inputMeterReadPending else { return }
        guard AVCaptureDevice.authorizationStatus(for: .audio) == .authorized else {
            reconcileInputMeters()
            return
        }
        inputMeterReadPending = true
        let bank = inputMeters
        bank.queue.async { [weak self] in
            let values = bank.read(epoch: epoch)
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                self.inputMeterReadPending = false
                guard self.inputMeterEpoch == epoch else { return }
                let allowed = Set(self.inputDevices.map(\.uid))
                let visible = values.filter { allowed.contains($0.key) }
                if self.inputMeterLevels != visible { self.inputMeterLevels = visible }
            }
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
        if let uid, let snapshot, !snapshot.devices.contains(where: { $0.uid == uid }) {
            refresh()
        }
    }

    func resetAll() {
        session.resetAll()
        publish()
    }

    func setSystemVolume(_ volume: Double) {
        enqueueHardwareChange(slider: "system") { $0.setSystemVolume(volume) }
    }

    func setSystemMuted(_ isMuted: Bool) {
        enqueueHardwareChange { $0.setSystemMuted(isMuted) }
    }

    func setSystemOutputDevice(uid: String) {
        guard !uid.isEmpty else { return }
        enqueueHardwareChange { $0.setDefaultOutputDevice(uid: uid) }
    }

    func setSystemInputDevice(uid: String) {
        guard inputDevices.contains(where: { $0.uid == uid && !$0.isDefault && $0.canSetDefault }) else { return }
        enqueueHardwareChange(completion: { [weak self] changed in
            self?.inputSelectionMessage = changed ? nil : "Could not switch the system microphone."
        }) { $0.setDefaultInputDevice(uid: uid) }
    }

    func setListedInputVolume(uid: String, volume: Double) {
        guard volume.isFinite, inputDevices.contains(where: { $0.uid == uid && $0.canControlVolume }) else { return }
        let clamped = min(1, max(0, volume))
        enqueueHardwareChange(slider: "input:" + uid, completion: { [weak self] changed in
            self?.inputSelectionMessage = changed ? nil : "Could not set this input's volume."
        }) { $0.setInputDeviceVolume(uid: uid, volume: clamped) }
    }

    func setOutputDeviceVolume(uid: String, volume: Double) {
        enqueueHardwareChange(slider: "device:" + uid) { $0.setOutputDeviceVolume(uid: uid, volume: volume) }
    }

    func setOutputDeviceMuted(uid: String, isMuted: Bool) {
        enqueueHardwareChange { $0.setOutputDeviceMuted(uid: uid, isMuted: isMuted) }
    }

    func setListedOutputVolume(uid: String, volume: Double) {
        enqueueHardwareChange(slider: "device:" + uid) { system in
            uid == system.defaultOutputUID()
                ? system.setSystemVolume(volume)
                : system.setOutputDeviceVolume(uid: uid, volume: volume)
        }
    }

    func setListedOutputMuted(uid: String, isMuted: Bool) {
        enqueueHardwareChange { system in
            uid == system.defaultOutputUID()
                ? system.setSystemMuted(isMuted)
                : system.setOutputDeviceMuted(uid: uid, isMuted: isMuted)
        }
    }

    func setHeadphoneListeningMode(_ mode: HeadphoneListeningMode, deviceUID: String) {
        enqueueHardwareChange { $0.setHeadphoneListeningMode(mode, deviceUID: deviceUID) }
    }

    private func enqueueHardwareChange(slider: String? = nil,
                                       completion: HardwareCompletion? = nil,
                                       _ action: @escaping HardwareChange) {
        guard !isShutdown, !sleeping else { return }
        // Keep only the latest adjacent value during a drag. A device switch
        // or mute is an ordering boundary and cannot be skipped.
        if let slider, let last = pendingHardwareChanges.last, last.0 == slider {
            pendingHardwareChanges[pendingHardwareChanges.count - 1] = (slider, action, completion)
        } else {
            pendingHardwareChanges.append((slider, action, completion))
        }
        drainHardwareChanges()
    }

    private func drainHardwareChanges() {
        guard !isShutdown, !sleeping, !hardwareChangeRunning,
              !pendingHardwareChanges.isEmpty else { return }
        let (_, change, completion) = pendingHardwareChanges.removeFirst()
        let generation = audioGeneration
        hardwareChangeRunning = true
        runAudio({ [system] in change(system) }) { [weak self] changed in
            guard let self else { return }
            self.hardwareChangeRunning = false
            if generation == self.audioGeneration {
                completion?(changed)
                if changed || completion != nil { self.refresh() }
            }
            self.drainHardwareChanges()
        }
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

    func loadLaunchAtLogin() {
        guard !loginItemBusy else { return }
        loginItemBusy = true
        loginQueue.async { [weak self, loginItem] in
            let status = loginItem.status()
            DispatchQueue.main.async { [weak self] in
                self?.finishLoginItemUpdate(status)
            }
        }
    }

    func setLaunchAtLogin(_ enabled: Bool) {
        guard loginItemEnabled != nil, !loginItemBusy else { return }
        loginItemBusy = true
        loginQueue.async { [weak self, loginItem] in
            let result = Result { try loginItem.setEnabled(enabled) }
            let status = (try? result.get()) ?? loginItem.status()
            DispatchQueue.main.async { [weak self] in
                self?.finishLoginItemUpdate(status, failed: (try? result.get()) == nil)
            }
        }
    }

    private func finishLoginItemUpdate(_ status: SMAppService.Status, failed: Bool = false) {
        loginItemEnabled = status == .enabled || status == .requiresApproval
        if failed {
            loginItemMessage = "Could not update the login item."
        } else if status == .requiresApproval {
            loginItemMessage = "Allow Soundpane in System Settings → Login Items & Extensions."
        } else {
            loginItemMessage = nil
        }
        loginItemBusy = false
    }

    func requestAddApp() {
        isAddingApp = true
    }

    func refresh() {
        guard !isShutdown, !sleeping else { return }
        if refreshRunning {
            refreshPending = true
            return
        }
        refreshRunning = true
        let generation = audioGeneration
        let requestedUIDs = Set(session.settings.values.compactMap(\.outputDeviceUID))
        runAudio({ [system] in
            let start = DispatchTime.now()
            let processes = system.processes()
            let devices = system.outputDevices()
            let output = system.systemOutputState()
            let listed = Set(devices.map(\.uid))
            let additional = requestedUIDs.subtracting(listed).filter { system.outputDeviceIsAvailable(uid: $0) }
            let controls = system.outputDeviceControls(for: devices, defaultOutputUID: output.outputDeviceUID)
            Self.logSlowOperation("audio discovery", since: start)
            return AudioSnapshot(processes: processes, devices: devices, systemOutput: output,
                                 inputDevices: system.inputDevices(), outputControls: controls,
                                 additionallyAvailableOutputs: additional)
        }) { [weak self] result in
            guard let self else { return }
            self.refreshRunning = false
            let again = self.refreshPending
            self.refreshPending = false
            if self.audioGeneration == generation, !self.isShutdown, !self.sleeping {
                self.snapshot = result
                self.session.ingest(result.processes, now: self.now())
                if self.devices != result.devices { self.devices = result.devices }
                if self.systemOutput != result.systemOutput { self.systemOutput = result.systemOutput }
                if self.inputDevices != result.inputDevices { self.inputDevices = result.inputDevices }
                self.reconcileInputMeters()
                let activity = ProcessIdentity.inputActivity(result.processes)
                if self.inputActivity != activity { self.inputActivity = activity }
                if self.outputDeviceControls != result.outputControls { self.outputDeviceControls = result.outputControls }
                self.publish()
            }
            if again { self.refresh() }
        }
    }

    func refreshMeterLevels() {
        guard !isShutdown, !sleeping else { return }
        refreshInputMeters()
        guard !meterReadRunning else { return }
        meterReadRunning = true
        let generation = audioGeneration
        runAudio({ [engine] in
            (engine.meterLevels().mapValues(Double.init), engine.outputMeterLevels().mapValues(Double.init))
        }) { [weak self] result in
            guard let self else { return }
            self.meterReadRunning = false
            guard self.audioGeneration == generation, !self.isShutdown, !self.sleeping else { return }
            if result.0 != self.appMeterLevels { self.appMeterLevels = result.0 }
            if result.1 != self.outputMeterLevels { self.outputMeterLevels = result.1 }
        }
    }

    func handleSleep() {
        guard !isShutdown, !sleeping else { return }
        sleeping = true
        stopInputMeters()
        inputActivity = []
        audioGeneration &+= 1
        snapshot = nil
        refreshPending = false
        routeSyncPending = false
        pendingHardwareChanges.removeAll()
        lastApplied = []
        appMeterLevels = [:]
        outputMeterLevels = [:]
        runAudio({ [engine] in engine.suspendAll() }) { _ in }
    }

    func handleWake() {
        guard !isShutdown else { return }
        sleeping = false
        forceEngineSync = true
        refresh()
    }

    func shutdown(completion: @escaping @MainActor () -> Void = {}) {
        guard !isShutdown else { return }
        isShutdown = true
        stopInputMeters()
        audioGeneration &+= 1
        pendingHardwareChanges.removeAll()
        lastApplied = []
        runAudio({ [system, engine] in
            system.stop()
            engine.onDevicePropertiesChanged = nil
            engine.shutdown()
        }) { _ in completion() }
    }

    private func publish() {
        let moment = now()
        let output = snapshot?.systemOutput.outputDeviceUID
        let nextRows = session.rows(devices: devices, defaultOutputUID: output, now: moment)
        if rows != nextRows { rows = nextRows }
        if pinnedApps != session.pinnedApps { pinnedApps = session.pinnedApps }
        let custom = !session.settings.isEmpty
        if hasCustomSettings != custom { hasCustomSettings = custom }
        if session.settings != lastSaved {
            store.save(session.settings)
            lastSaved = session.settings
        }
        if session.pinnedApps != lastSavedPins {
            store.savePinned(session.pinnedApps)
            lastSavedPins = session.pinnedApps
        }
        reconcileRoutes()
    }

    private func reconcileRoutes() {
        guard !sleeping, !isShutdown, let snapshot else { return }
        if routeSyncRunning {
            routeSyncPending = true
            return
        }
        let routes = session.routes(
            devices: snapshot.devices,
            defaultOutputUID: snapshot.systemOutput.outputDeviceUID,
            now: now(),
            isOutputAvailable: { snapshot.additionallyAvailableOutputs.contains($0) }
        )
        guard forceEngineSync || routes != lastApplied else { return }
        let generation = audioGeneration
        forceEngineSync = false
        routeSyncRunning = true
        runAudio({ [engine] in
            let start = DispatchTime.now()
            let started = engine.sync(routes: routes)
            Self.logSlowOperation("route update", since: start)
            return (started, engine.statusMessage)
        }) { [weak self] result in
            guard let self else { return }
            self.routeSyncRunning = false
            let again = self.routeSyncPending
            self.routeSyncPending = false
            if self.audioGeneration == generation, !self.isShutdown, !self.sleeping {
                self.lastApplied = routes.filter { result.0.contains($0.bundleID) }
                if self.statusMessage != result.1 { self.statusMessage = result.1 }
            }
            if again { self.reconcileRoutes() }
        }
    }

    private func runAudio<T>(_ job: @escaping () -> T, completion: @escaping @MainActor (T) -> Void) {
        guard let audioQueue else {
            completion(job())
            return
        }
        audioQueue.async(execute: DispatchWorkItem {
            let result = job()
            DispatchQueue.main.async { completion(result) }
        })
    }

    private nonisolated static func logSlowOperation(_ operation: String, since start: DispatchTime) {
        let millis = (DispatchTime.now().uptimeNanoseconds - start.uptimeNanoseconds) / 1_000_000
        if millis >= 100 {
            logger.notice("Slow \(operation, privacy: .public): \(millis, privacy: .public) ms")
        }
    }
}
