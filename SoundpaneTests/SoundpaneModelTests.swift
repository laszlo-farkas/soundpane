import XCTest

@MainActor
final class SoundpaneModelTests: XCTestCase {
    override func setUp() {
        super.setUp()
        UsageLicenseGate.accept()
    }

    func testSpotifyAt40AndZoomOnHeadphones() {
        let harness = Harness()
        harness.system.deviceList = [harness.speakers, harness.headphones]
        harness.system.defaultUID = harness.speakers.uid
        harness.system.processList = [
            harness.playing("com.spotify.client", "Spotify", id: 1, pid: 10),
            harness.playing("us.zoom.xos", "zoom.us", id: 2, pid: 11),
        ]
        let model = harness.makeModel()

        model.setVolume(bundleID: "com.spotify.client", volume: 0.4)
        model.setOutputDevice(bundleID: "us.zoom.xos", uid: harness.headphones.uid, name: harness.headphones.name)

        let routes = harness.engine.applied.last ?? []
        XCTAssertEqual(routes.map(\.bundleID), ["com.spotify.client", "us.zoom.xos"])
        XCTAssertEqual(routes[0].outputDeviceUID, harness.speakers.uid)
        XCTAssertEqual(routes[0].gain, AppAudioSetting(volume: 0.4, isMuted: false, outputDeviceUID: nil, outputDeviceName: nil).gain)
        XCTAssertEqual(routes[1].outputDeviceUID, harness.headphones.uid)
        XCTAssertEqual(routes[1].gain, 1)
        XCTAssertEqual(harness.store.load()["com.spotify.client"]?.volume, 0.4)
        XCTAssertEqual(harness.store.load()["us.zoom.xos"]?.outputDeviceUID, harness.headphones.uid)
    }

    func testHeadphonesLeaveAndComeBack() {
        let harness = Harness()
        harness.system.deviceList = [harness.speakers, harness.headphones]
        harness.system.defaultUID = harness.speakers.uid
        harness.system.processList = [harness.playing("us.zoom.xos", "zoom.us")]
        let model = harness.makeModel(pinned: [PinnedApp(bundleID: "us.zoom.xos", displayName: "zoom.us")])
        model.setOutputDevice(bundleID: "us.zoom.xos", uid: harness.headphones.uid, name: harness.headphones.name)

        harness.system.deviceList = [harness.speakers]
        model.refresh()
        XCTAssertEqual(harness.engine.applied.last?.first?.outputDeviceUID, harness.speakers.uid)
        XCTAssertEqual(model.rows.first?.fallbackNote, "Using system output until Headphones returns.")
        XCTAssertEqual(harness.store.load()["us.zoom.xos"]?.outputDeviceUID, harness.headphones.uid)

        harness.system.deviceList = [harness.speakers, harness.headphones]
        model.refresh()
        XCTAssertEqual(harness.engine.applied.last?.first?.outputDeviceUID, harness.headphones.uid)
        XCTAssertNil(model.rows.first?.fallbackNote)
    }

    func testSleepDropsTheRouteAndWakeRestoresIt() {
        let harness = Harness()
        harness.system.deviceList = [harness.speakers]
        harness.system.defaultUID = harness.speakers.uid
        harness.system.processList = [harness.playing("com.spotify.client", "Spotify")]
        let model = harness.makeModel()
        model.setVolume(bundleID: "com.spotify.client", volume: 0.4)
        let before = harness.engine.applied.count

        model.handleSleep()
        XCTAssertEqual(harness.engine.suspendCount, 1)
        let syncsWhileAsleep = harness.engine.syncCount
        model.refresh()
        XCTAssertEqual(harness.engine.syncCount, syncsWhileAsleep)
        XCTAssertEqual(harness.engine.applied.count, before)

        model.handleWake()
        XCTAssertGreaterThan(harness.engine.applied.count, before)
        XCTAssertEqual(harness.engine.applied.last?.first?.gain, AppAudioSetting(volume: 0.4, isMuted: false, outputDeviceUID: nil, outputDeviceName: nil).gain)
    }

    func testRelaunchReappliesTheSavedRoute() {
        let harness = Harness()
        harness.system.deviceList = [harness.speakers]
        harness.system.defaultUID = harness.speakers.uid
        harness.system.processList = [harness.playing("com.spotify.client", "Spotify", id: 1, pid: 10)]
        let model = harness.makeModel(pinned: [PinnedApp(bundleID: "com.spotify.client", displayName: "Spotify")])
        model.setMuted(bundleID: "com.spotify.client", isMuted: true)

        harness.system.processList = []
        harness.clock.date = harness.clock.date.addingTimeInterval(AudioSessionModel.processObjectHoldInterval + 0.1)
        model.refresh()
        XCTAssertEqual(harness.engine.applied.last, [])
        XCTAssertEqual(model.rows.map(\.bundleID), ["com.spotify.client"])

        harness.system.processList = [harness.playing("com.spotify.client", "Spotify", id: 8, pid: 80)]
        model.refresh()
        XCTAssertEqual(harness.engine.applied.last?.first?.processObjectIDs, [8])
        XCTAssertEqual(harness.engine.applied.last?.first?.gain, 0)
    }

    func testResetAndReturningToSystemVolumeStopRouting() {
        let harness = Harness()
        harness.system.deviceList = [harness.speakers]
        harness.system.defaultUID = harness.speakers.uid
        harness.system.processList = [
            harness.playing("com.spotify.client", "Spotify", id: 1, pid: 10),
            harness.playing("us.zoom.xos", "zoom.us", id: 2, pid: 11),
        ]
        let model = harness.makeModel()
        model.setVolume(bundleID: "com.spotify.client", volume: 0.4)
        model.setVolume(bundleID: "com.spotify.client", volume: 1)
        XCTAssertEqual(harness.engine.applied.last, [])
        XCTAssertFalse(model.hasCustomSettings)

        model.setVolume(bundleID: "us.zoom.xos", volume: 0.8)
        model.resetAll()
        XCTAssertEqual(harness.engine.applied.last, [])
        XCTAssertTrue(harness.store.load().isEmpty)
    }

    func testPinnedAppRemainsAfterTheRecentWindow() {
        let harness = Harness()
        harness.system.deviceList = [harness.speakers]
        harness.system.defaultUID = harness.speakers.uid
        harness.system.processList = [harness.playing("com.spotify.client", "Spotify")]
        let model = harness.makeModel(pinned: [PinnedApp(bundleID: "com.spotify.client", displayName: "Spotify")])
        harness.system.processList = []
        model.refresh()
        XCTAssertEqual(model.rows.map(\.bundleID), ["com.spotify.client"])

        harness.clock.date = harness.clock.date.addingTimeInterval(181)
        model.refresh()
        XCTAssertEqual(model.rows.map(\.bundleID), ["com.spotify.client"])
    }

    func testPinnedAppsReloadFromStorage() {
        let harness = Harness()
        harness.store.savePinned([PinnedApp(bundleID: "com.spotify.client", displayName: "Spotify")])
        let model = harness.makeModel()
        XCTAssertEqual(model.rows.map(\.bundleID), ["com.spotify.client"])
    }

    func testAFailedStartIsRetriedOnTheNextRefresh() {
        let harness = Harness()
        harness.system.deviceList = [harness.speakers]
        harness.system.defaultUID = harness.speakers.uid
        harness.system.processList = [harness.playing("com.spotify.client", "Spotify")]
        harness.engine.failing = ["com.spotify.client"]
        let model = harness.makeModel()
        model.setVolume(bundleID: "com.spotify.client", volume: 0.4)
        XCTAssertEqual(harness.engine.syncCount, 1)

        model.refresh()
        XCTAssertEqual(harness.engine.syncCount, 2)

        harness.engine.failing = []
        model.refresh()
        XCTAssertEqual(harness.engine.syncCount, 3)
        XCTAssertEqual(harness.engine.applied.last?.first?.gain, AppAudioSetting(volume: 0.4, isMuted: false, outputDeviceUID: nil, outputDeviceName: nil).gain)

        model.refresh()
        XCTAssertEqual(harness.engine.syncCount, 3)
    }

    func testSavedSettingsApplyInANewSession() {
        let harness = Harness()
        harness.system.deviceList = [harness.speakers]
        harness.system.defaultUID = harness.speakers.uid
        harness.system.processList = [harness.playing("com.spotify.client", "Spotify")]
        let first = harness.makeModel(pinned: [PinnedApp(bundleID: "com.spotify.client", displayName: "Spotify")])
        first.setVolume(bundleID: "com.spotify.client", volume: 0.4)
        first.shutdown()

        let second = harness.makeModel()
        XCTAssertEqual(second.rows.first?.setting.volume, 0.4)
        XCTAssertEqual(harness.engine.applied.last?.first?.bundleID, "com.spotify.client")
    }

    func testDefaultOutputChangeDoesNotResyncUnchangedRoutes() {
        let harness = Harness()
        harness.system.deviceList = [harness.speakers, harness.headphones]
        harness.system.defaultUID = harness.speakers.uid
        harness.system.processList = [harness.playing("us.zoom.xos", "zoom.us")]
        let model = harness.makeModel()
        model.setOutputDevice(bundleID: "us.zoom.xos", uid: harness.headphones.uid, name: harness.headphones.name)
        let syncsAfterRoute = harness.engine.syncCount

        harness.system.defaultUID = harness.headphones.uid
        harness.system.emit()
        XCTAssertEqual(harness.engine.applied.last?.first?.outputDeviceUID, harness.headphones.uid)
        XCTAssertEqual(harness.engine.syncCount, syncsAfterRoute)
    }

    func testAppBoostDoesNotDuckMasterVolume() {
        let harness = Harness()
        harness.system.deviceList = [harness.speakers]
        harness.system.defaultUID = harness.speakers.uid
        harness.system.systemVolume = 1
        harness.system.processList = [harness.playing("us.zoom.xos", "zoom.us")]
        let model = harness.makeModel(pinned: [PinnedApp(bundleID: "us.zoom.xos", displayName: "zoom.us")])
        model.setVolume(bundleID: "us.zoom.xos", volume: 2)
        XCTAssertEqual(harness.system.systemVolume, 1)
        XCTAssertEqual(harness.store.load()["us.zoom.xos"]?.volume, 2)
    }
}

@MainActor
private final class Harness {
    let speakers = OutputDeviceSnapshot(uid: "speakers", name: "Speakers")
    let headphones = OutputDeviceSnapshot(uid: "headphones", name: "Headphones")
    let system = FakeSystem()
    let engine = FakeEngine()
    let store: SettingsStore
    let clock = Clock(Date(timeIntervalSince1970: 10_000))

    init() {
        store = SettingsStore(storage: MemoryStore())
    }

    func makeModel(pinned: [PinnedApp] = []) -> SoundpaneModel {
        if !pinned.isEmpty {
            store.savePinned(pinned)
        }
        let clock = clock
        return SoundpaneModel(
            store: store,
            engine: engine,
            system: system,
            now: { clock.date },
            recentWindow: 180
        )
    }

    func playing(_ bundle: String, _ name: String, id: UInt32 = 1, pid: Int32 = 10) -> ProcessSnapshot {
        ProcessSnapshot(
            processObjectID: id,
            pid: pid,
            bundleID: bundle,
            displayName: name,
            executableName: name,
            isProducingAudio: true
        )
    }
}

private final class Clock: @unchecked Sendable {
    var date: Date
    init(_ date: Date) { self.date = date }
}

private final class FakeSystem: SystemAudioProviding {
    var processList: [ProcessSnapshot] = []
    var deviceList: [OutputDeviceSnapshot] = []
    var defaultUID: String?
    private var onChange: (() -> Void)?

    func start(onChange: @escaping () -> Void) {
        self.onChange = onChange
    }

    func stop() {}

    func processes() -> [ProcessSnapshot] { processList }

    func outputDevices() -> [OutputDeviceSnapshot] { deviceList }

    func outputDeviceIsAvailable(uid: String) -> Bool {
        deviceList.contains(where: { $0.uid == uid })
    }

    func defaultOutputUID() -> String? { defaultUID }

    var systemVolume: Double = 1
    var systemMuted = false

    func systemOutputState() -> SystemOutputState {
        let device = deviceList.first(where: { $0.uid == defaultUID }) ?? deviceList.first
        return SystemOutputState(
            volume: systemVolume,
            isMuted: systemMuted,
            outputDeviceUID: device?.uid,
            outputDeviceName: device?.name,
            canControlVolume: true
        )
    }

    func setSystemVolume(_ volume: Double) -> Bool {
        systemVolume = volume
        return true
    }

    func setSystemMuted(_ isMuted: Bool) -> Bool {
        systemMuted = isMuted
        return true
    }

    func setDefaultOutputDevice(uid: String) -> Bool {
        defaultUID = uid
        return true
    }

    func outputDeviceControls(defaultOutputUID: String?) -> [OutputDeviceControlState] {
        deviceList.map { device in
            OutputDeviceControlState(
                uid: device.uid,
                name: device.name,
                isBluetooth: device.isBluetooth,
                isVirtual: device.isVirtual,
                isSystemDefault: device.uid == defaultOutputUID,
                volume: device.uid == defaultUID ? systemVolume : 1,
                isMuted: device.uid == defaultUID ? systemMuted : false,
                canControlVolume: true,
                headphoneAccessory: .empty
            )
        }
    }

    func setOutputDeviceVolume(uid: String, volume: Double) -> Bool {
        if uid == defaultUID { systemVolume = volume }
        return true
    }

    func setOutputDeviceMuted(uid: String, isMuted: Bool) -> Bool {
        if uid == defaultUID { systemMuted = isMuted }
        return true
    }

    func setHeadphoneListeningMode(_ mode: HeadphoneListeningMode, deviceUID: String) -> Bool { true }

    func observeSleep(willSleep: @escaping () -> Void, didWake: @escaping () -> Void) {}

    func emit() { onChange?() }
}

private final class FakeEngine: AudioRoutingEngine {
    private(set) var applied: [[RouteRequest]] = []
    private(set) var suspendCount = 0
    private(set) var syncCount = 0
    var failing: Set<String> = []
    var statusMessage: String?
    var onDevicePropertiesChanged: (() -> Void)?

    func sync(routes: [RouteRequest]) -> Set<String> {
        syncCount += 1
        applied.append(routes)
        return Set(routes.map(\.bundleID).filter { !failing.contains($0) })
    }

    func suspendAll() {
        suspendCount += 1
    }

    func shutdown() {
        suspendAll()
    }

    func meterLevels() -> [String: Float] { [:] }

    func outputMeterLevels() -> [String: Float] { [:] }
}
