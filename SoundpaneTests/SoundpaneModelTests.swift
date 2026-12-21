import SwiftUI
import XCTest
import Combine
import ServiceManagement

@MainActor
final class SoundpaneModelTests: XCTestCase {
    override func setUp() {
        super.setUp()
        UsageLicenseGate.accept()
    }

    func testMixerSurfaceObscuresLightAndDarkWindowsInBothAppearances() throws {
        let harness = Harness()
        harness.system.deviceList = [harness.speakers, harness.headphones]
        harness.system.defaultUID = harness.speakers.uid
        harness.system.processList = (1...6).map {
            harness.playing("com.example.fixture\($0)", "Fixture \($0)", id: UInt32($0), pid: Int32($0))
        }
        let model = harness.makeModel()

        func capture(_ scheme: ColorScheme, over backdrop: Color) throws -> NSBitmapImageRep {
            let host = NSHostingView(rootView: MenuBarPanel(model: model)
                .environment(\.colorScheme, scheme)
                .padding(8)
                .background(backdrop))
            host.frame = NSRect(origin: .zero, size: host.fittingSize)
            host.layoutSubtreeIfNeeded()
            host.displayIfNeeded()
            XCTAssertGreaterThan(host.bounds.height, 160)
            XCTAssertGreaterThan(host.bounds.width, 400)
            let bitmap = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
            host.cacheDisplay(in: host.bounds, to: bitmap)
            return bitmap
        }

        for scheme in [ColorScheme.light, .dark] {
            let light = try capture(scheme, over: .white)
            let dark = try capture(scheme, over: .black)
            XCTAssertEqual(light.pixelsHigh, dark.pixelsHigh)
            let middle = light.pixelsHigh / 2
            let whiteMargin = try XCTUnwrap(light.colorAt(x: 2, y: middle)?.usingColorSpace(.deviceRGB))
            let blackMargin = try XCTUnwrap(dark.colorAt(x: 2, y: middle)?.usingColorSpace(.deviceRGB))
            XCTAssertGreaterThan(whiteMargin.redComponent - blackMargin.redComponent, 0.9)
            let inset = light.pixelsHigh / 10
            for x in [light.pixelsWide / 10, light.pixelsWide / 2, light.pixelsWide * 9 / 10] {
                for y in stride(from: inset, to: light.pixelsHigh - inset, by: 13) {
                    let a = try XCTUnwrap(light.colorAt(x: x, y: y)?.usingColorSpace(.deviceRGB))
                    let b = try XCTUnwrap(dark.colorAt(x: x, y: y)?.usingColorSpace(.deviceRGB))
                    XCTAssertEqual(a.redComponent, b.redComponent, accuracy: 0.025, "\(scheme) at \(x),\(y)")
                    XCTAssertEqual(a.greenComponent, b.greenComponent, accuracy: 0.025)
                    XCTAssertEqual(a.blueComponent, b.blueComponent, accuracy: 0.025)
                }
            }
        }
    }

    func testSystemMicrophoneSelectionDoesNotChangeAppOutput() {
        let harness = Harness()
        harness.system.deviceList = [harness.speakers, harness.headphones]
        harness.system.defaultUID = harness.speakers.uid
        harness.system.microphones = [.init(uid: "built-in", name: "Built-in", isDefault: true),
                                      .init(uid: "usb", name: "USB microphone", isDefault: false)]
        let model = harness.makeModel()
        XCTAssertEqual(model.inputDevices.first(where: \.isDefault)?.uid, "built-in")
        model.setSystemInputDevice(uid: "built-in")
        model.setSystemInputDevice(uid: "missing")
        XCTAssertTrue(harness.system.inputRequests.isEmpty)
        model.setSystemInputDevice(uid: "usb")
        XCTAssertEqual(harness.system.inputRequests, ["usb"])
        XCTAssertEqual(model.inputDevices.first(where: \.isDefault)?.uid, "usb")
        XCTAssertEqual(model.systemOutput.outputDeviceUID, harness.speakers.uid)
        XCTAssertNil(model.inputSelectionMessage)
    }

    func testFailedMicrophoneChangeKeepsCurrentChoiceAndExplainsFailure() {
        let harness = Harness()
        harness.system.microphones = [.init(uid: "built-in", name: "Built-in", isDefault: true),
                                      .init(uid: "usb", name: "USB", isDefault: false)]
        let model = harness.makeModel()
        harness.system.failInputSelection = true
        model.setSystemInputDevice(uid: "usb")
        XCTAssertEqual(model.inputDevices.first(where: \.isDefault)?.uid, "built-in")
        XCTAssertNotNil(model.inputSelectionMessage)
        harness.system.failInputSelection = false
        model.setSystemInputDevice(uid: "usb")
        XCTAssertNil(model.inputSelectionMessage)
    }

    func testInputGainUsesExactUIDAndRefusesReadOnlyOrInvalidRequests() {
        let h = Harness()
        h.system.deviceList = [h.speakers]
        h.system.defaultUID = h.speakers.uid
        h.system.microphones = [
            .init(uid: "mic1", name: "USB microphone", isDefault: true, volume: 0.5, canControlVolume: true),
            .init(uid: "mic2", name: "USB microphone", isDefault: false, volume: 0.8, canControlVolume: true),
            .init(uid: "fixed", name: "Fixed input", isDefault: false, canSetDefault: false)
        ]
        let model = h.makeModel()
        model.setListedInputVolume(uid: "missing", volume: 0.5)
        model.setListedInputVolume(uid: "fixed", volume: 0.5)
        model.setListedInputVolume(uid: "mic1", volume: .nan)
        model.setSystemInputDevice(uid: "fixed")
        XCTAssertTrue(h.system.inputGainRequests.isEmpty)
        XCTAssertTrue(h.system.inputRequests.isEmpty)

        model.setListedInputVolume(uid: "mic2", volume: 1.8)
        XCTAssertEqual(h.system.inputGainRequests.map(\.0), ["mic2"])
        XCTAssertEqual(h.system.inputGainRequests.map(\.1), [1])
        XCTAssertEqual(model.inputDevices.first { $0.uid == "mic1" }?.volume, 0.5)
        XCTAssertEqual(model.inputDevices.first { $0.uid == "mic2" }?.volume, 1)
        XCTAssertEqual(model.inputDevices.first(where: \.isDefault)?.uid, "mic1")
        XCTAssertEqual(model.systemOutput.outputDeviceUID, h.speakers.uid)

        h.system.rejectInputGain = true
        model.setListedInputVolume(uid: "mic2", volume: 0.25)
        XCTAssertEqual(model.inputDevices.first { $0.uid == "mic2" }?.volume, 1)
        XCTAssertEqual(model.inputSelectionMessage, "Could not set this input's volume.")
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
    func testSlowDiscoveryLeavesMainActorFreeAndCoalescesRefreshes() async {
        let harness = Harness()
        let readStarted = expectation(description: "discovery started")
        let followUp = expectation(description: "single trailing refresh")
        let release = DispatchSemaphore(value: 0)
        var calls = 0  // Only touched by the test audio queue until shutdown completes.
        harness.system.readProcesses = {
            XCTAssertFalse(Thread.isMainThread)
            calls += 1
            if calls == 1 {
                readStarted.fulfill()
                XCTAssertEqual(release.wait(timeout: .now() + 2), .success)
            }
            if calls == 2 { followUp.fulfill() }
            return []
        }
        let model = harness.makeModel(queue: DispatchQueue(label: "test.audio.discovery"))
        await fulfillment(of: [readStarted], timeout: 1)
        let mainTurn = expectation(description: "UI queue remains available")
        DispatchQueue.main.async {
            for _ in 0..<20 { model.refresh() }
            mainTurn.fulfill()
        }
        await fulfillment(of: [mainTurn], timeout: 1)
        release.signal()
        await fulfillment(of: [followUp], timeout: 1)
        await stop(model)
        XCTAssertEqual(calls, 2)
    }

    func testStaleDiscoveryDoesNotPublishAfterSleepAndWake() async {
        let harness = Harness()
        harness.system.deviceList = [harness.speakers]
        harness.system.defaultUID = harness.speakers.uid
        let first = expectation(description: "old discovery in flight")
        let release = DispatchSemaphore(value: 0)
        let oldProcess = harness.playing("test.old", "Old")
        let freshProcess = harness.playing("test.fresh", "Fresh")
        var calls = 0
        harness.system.readProcesses = {
            calls += 1
            if calls == 1 {
                first.fulfill()
                XCTAssertEqual(release.wait(timeout: .now() + 2), .success)
                return [oldProcess]
            }
            return [freshProcess]
        }
        let model = harness.makeModel(
            pinned: [PinnedApp(bundleID: "test.old", displayName: "Old"), PinnedApp(bundleID: "test.fresh", displayName: "Fresh")],
            queue: DispatchQueue(label: "test.audio.sleep")
        )
        let fresh = expectation(description: "fresh snapshot published")
        var published: [[String]] = []
        let token = model.$rows.dropFirst().sink { rows in
            let producing = rows.filter(\.isProducingAudio).map(\.bundleID)
            published.append(producing)
            if producing == ["test.fresh"] { fresh.fulfill() }
        }
        await fulfillment(of: [first], timeout: 1)
        model.handleSleep()
        model.handleWake()
        release.signal()
        await fulfillment(of: [fresh], timeout: 2)
        await stop(model)
        XCTAssertEqual(published, [["test.fresh"]])
        XCTAssertGreaterThanOrEqual(harness.engine.suspendCount, 1)
        withExtendedLifetime(token) {}
    }

    func testSlowRouteApplyUsesLatestSliderGainWithoutBlockingMain() async {
        let harness = Harness()
        harness.system.deviceList = [harness.speakers]
        harness.system.defaultUID = harness.speakers.uid
        harness.system.processList = [harness.playing("test.audio", "Test Audio")]
        let first = expectation(description: "first routing call blocked on audio queue")
        let second = expectation(description: "latest gain reconciled")
        let release = DispatchSemaphore(value: 0)
        harness.engine.onSync = { count in
            XCTAssertFalse(Thread.isMainThread)
            if count == 1 {
                first.fulfill()
                XCTAssertEqual(release.wait(timeout: .now() + 2), .success)
            } else if count == 2 { second.fulfill() }
        }
        let model = harness.makeModel(
            pinned: [PinnedApp(bundleID: "test.audio", displayName: "Test Audio")],
            queue: DispatchQueue(label: "test.audio.routes")
        )
        model.setVolume(bundleID: "test.audio", volume: 0.4)
        await fulfillment(of: [first], timeout: 1)
        model.setVolume(bundleID: "test.audio", volume: 0.5)
        model.setVolume(bundleID: "test.audio", volume: 0.8)
        XCTAssertEqual(model.rows.first?.setting.volume, 0.8)
        release.signal()
        await fulfillment(of: [second], timeout: 1)
        await stop(model)
        XCTAssertEqual(harness.engine.applied.map { $0.first?.gain }, [
            AppAudioSetting(volume: 0.4, isMuted: false, outputDeviceUID: nil, outputDeviceName: nil).gain,
            AppAudioSetting(volume: 0.8, isMuted: false, outputDeviceUID: nil, outputDeviceName: nil).gain
        ])
    }

    func testOpeningSettingsReadsExistingLoginItemWithoutWritingIt() async {
        let harness = Harness()
        let unexpectedWrite = expectation(description: "opening settings never registers or unregisters")
        unexpectedWrite.isInverted = true
        let service = LaunchAtLogin.Service(
            status: {
                XCTAssertFalse(Thread.isMainThread)
                return .enabled
            },
            register: { unexpectedWrite.fulfill() },
            unregister: { unexpectedWrite.fulfill() }
        )
        let model = harness.makeModel(loginItem: service)
        let loaded = expectation(description: "enabled state loaded")
        let token = model.$loginItemEnabled.dropFirst().sink { value in
            if value == true { loaded.fulfill() }
        }
        model.loadLaunchAtLogin()
        await fulfillment(of: [loaded], timeout: 1)
        await fulfillment(of: [unexpectedWrite], timeout: 0.1)
        withExtendedLifetime(token) {}
    }

    func testPendingApprovalIsNotRegisteredTwiceButCanBeDisabled() throws {
        var status = SMAppService.Status.requiresApproval
        var writes = [String]()
        let service = LaunchAtLogin.Service(
            status: { status },
            register: { writes.append("register"); status = .enabled },
            unregister: { writes.append("unregister"); status = .notRegistered }
        )
        XCTAssertEqual(try service.setEnabled(true), .requiresApproval)
        XCTAssertTrue(writes.isEmpty)
        XCTAssertEqual(try service.setEnabled(false), .notRegistered)
        XCTAssertEqual(try service.setEnabled(false), .notRegistered)
        XCTAssertEqual(try service.setEnabled(true), .enabled)
        XCTAssertEqual(writes, ["unregister", "register"])
    }

    private func stop(_ model: SoundpaneModel) async {
        let stopped = expectation(description: "audio queue stopped")
        model.shutdown { stopped.fulfill() }
        await fulfillment(of: [stopped], timeout: 2)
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

    func makeModel(
        pinned: [PinnedApp] = [],
        queue: DispatchQueue? = nil,
        loginItem: LaunchAtLogin.Service = .system
    ) -> SoundpaneModel {
        if !pinned.isEmpty {
            store.savePinned(pinned)
        }
        let clock = clock
        return SoundpaneModel(
            store: store,
            engine: engine,
            system: system,
            audioQueue: queue,
            loginItem: loginItem,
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

    var readProcesses: (() -> [ProcessSnapshot])?
    func processes() -> [ProcessSnapshot] { readProcesses?() ?? processList }

    func outputDevices() -> [OutputDeviceSnapshot] { deviceList }

    var microphones: [InputDeviceSnapshot] = []
    var inputRequests: [String] = []
    var failInputSelection = false
    var rejectInputGain = false
    var inputGainRequests: [(String, Double)] = []

    func inputDevices() -> [InputDeviceSnapshot] { microphones }

    func setDefaultInputDevice(uid: String) -> Bool {
        inputRequests.append(uid)
        guard !failInputSelection, microphones.contains(where: { $0.uid == uid }) else { return false }
        microphones = microphones.map {
            .init(uid: $0.uid, name: $0.name, isDefault: $0.uid == uid, volume: $0.volume,
                  canControlVolume: $0.canControlVolume, canSetDefault: $0.canSetDefault)
        }
        return true
    }

    func setInputDeviceVolume(uid: String, volume: Double) -> Bool {
        inputGainRequests.append((uid, volume))
        guard !rejectInputGain,
              let index = microphones.firstIndex(where: { $0.uid == uid && $0.canControlVolume }) else { return false }
        microphones[index].volume = volume
        return true
    }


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

    func outputDeviceControls(for devices: [OutputDeviceSnapshot], defaultOutputUID: String?) -> [OutputDeviceControlState] {
        devices.map { device in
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
    var onSync: ((Int) -> Void)?
    var onDevicePropertiesChanged: (() -> Void)?

    func sync(routes: [RouteRequest]) -> Set<String> {
        syncCount += 1
        onSync?(syncCount)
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
