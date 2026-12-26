import SwiftUI
import XCTest
import Combine
import ServiceManagement
import AppKit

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

    func testActiveOnlyShowsUnpinnedAndPreservesPinsAndNoNewPassiveTap() {
        let h = Harness()
        h.system.deviceList = [h.speakers]
        h.system.defaultUID = h.speakers.uid
        var micOnly = h.playing("test.mic", "Input Only", id: 4)
        micOnly.isProducingAudio = false
        micOnly.isUsingAudioInput = true
        h.system.processList = [h.playing("test.unpinned", "Unpinned", id: 2), micOnly]
        let pin = PinnedApp(bundleID: "test.idle", displayName: "Idle Pin")
        let m = h.makeModel(pinned: [pin])
        let prior = h.engine.syncCount
        XCTAssertEqual(m.rows.map(\.bundleID), [pin.bundleID])
        m.setActiveAppsOnly(true)
        XCTAssertEqual(m.rows.map(\.bundleID), ["test.unpinned"])
        XCTAssertFalse(m.rows[0].isPinned)
        XCTAssertEqual(h.engine.syncCount, prior)
        XCTAssertTrue(h.engine.applied.flatMap { $0 }.isEmpty)
        XCTAssertEqual(h.store.loadPinned(), [pin])
        XCTAssertTrue(h.store.load().isEmpty)
        m.setVolume(bundleID: "test.unpinned", volume: 0.4)
        XCTAssertEqual(h.engine.applied.last?.first?.bundleID, "test.unpinned")
        h.system.processList = [micOnly]
        m.refresh()
        XCTAssertTrue(m.rows.isEmpty) // ongoing route hold does not imply active stream
        m.setActiveAppsOnly(false)
        XCTAssertEqual(m.rows.map(\.bundleID), [pin.bundleID])
        XCTAssertEqual(h.store.load()["test.unpinned"]?.volume, 0.4)
        XCTAssertEqual(h.store.loadPinned(), [pin])
        XCTAssertFalse(h.store.loadCustomization().activeAppsOnly)
    }

    func testActiveOnlyGroupsHelperOutputAndShowsPinnedActiveWithoutChangingRoute() {
        let h = Harness()
        h.system.deviceList = [h.speakers]
        h.system.defaultUID = h.speakers.uid
        h.system.processList = [
            .init(processObjectID: 1, pid: 10, bundleID: "com.google.Chrome.helper", displayName: "Chrome", executableName: "Chrome Helper", isProducingAudio: true, responsibleBundleID: "com.google.Chrome"),
            .init(processObjectID: 2, pid: 11, bundleID: "com.google.Chrome.helper", displayName: "Chrome", executableName: "Chrome Helper", isProducingAudio: true, responsibleBundleID: "com.google.Chrome")
        ]
        let m = h.makeModel(pinned: [.init(bundleID: "com.google.Chrome", displayName: "Chrome")])
        let original = h.engine.applied
        m.setActiveAppsOnly(true)
        XCTAssertEqual(m.rows.map(\.bundleID), ["com.google.Chrome"])
        XCTAssertTrue(m.rows[0].isPinned)
        XCTAssertEqual(h.engine.applied, original)
    }

    func testHideDirectionsAndCurrentDefaultPreserveRawRoutesAndPins() {
        let h = Harness()
        let shared = OutputDeviceSnapshot(uid: "shared", name: "USB", isVirtual: true)
        h.system.deviceList = [h.speakers, shared, h.headphones]
        h.system.defaultUID = h.speakers.uid
        h.system.microphones = [.init(uid: "shared", name: "USB Input", isDefault: false),
                               .init(uid: "mic", name: "Mic", isDefault: true)]
        h.system.processList = [h.playing("test.player", "Player")]
        let m = h.makeModel(pinned: [.init(bundleID: "test.player", displayName: "Player")])
        m.setOutputDevice(bundleID: "test.player", uid: shared.uid, name: shared.name)
        let route = h.engine.applied.last
        let count = h.engine.syncCount
        m.setDeviceHidden(true, uid: shared.uid, direction: .output)
        XCTAssertFalse(m.visibleOutputControls.contains { $0.uid == shared.uid })
        XCTAssertTrue(m.visibleInputDevices.contains { $0.uid == shared.uid })
        XCTAssertTrue(m.devices.contains { $0.uid == shared.uid })
        XCTAssertEqual(h.engine.applied.last, route)
        XCTAssertEqual(h.engine.syncCount, count)
        XCTAssertEqual(m.appOutputDevices(for: m.rows[0]).first { $0.uid == shared.uid }?.name, "USB (hidden)")
        XCTAssertEqual(m.rows[0].outputPickerSelection, shared.uid)
        m.setDeviceHidden(true, uid: shared.uid, direction: .input)
        XCTAssertFalse(m.visibleInputDevices.contains { $0.uid == shared.uid })
        m.setDeviceHidden(true, uid: h.speakers.uid, direction: .output)
        m.setDeviceHidden(true, uid: "mic", direction: .input)
        XCTAssertTrue(m.visibleOutputControls.contains { $0.uid == h.speakers.uid })
        XCTAssertTrue(m.visibleInputDevices.contains { $0.uid == "mic" })
        XCTAssertTrue(h.system.outputRequests.isEmpty)
        XCTAssertTrue(h.system.inputRequests.isEmpty)
        m.setOutputDevice(bundleID: "test.player", uid: nil, name: nil)
        XCTAssertFalse(m.appOutputDevices(for: m.rows[0]).contains { $0.uid == shared.uid })
        XCTAssertNil(h.store.load()["test.player"])
        XCTAssertEqual(h.store.loadCustomization().hiddenInputs["shared"], "USB Input")
        XCTAssertEqual(h.store.loadCustomization().hiddenOutputs["shared"], "USB")
    }

    func testHiddenUnavailableRemainsManageableAndLeavesFallbackIntact() {
        let h = Harness()
        h.system.deviceList = [h.speakers, h.headphones]
        h.system.defaultUID = h.speakers.uid
        h.system.processList = [h.playing("test.player", "Player")]
        let m = h.makeModel(pinned: [.init(bundleID: "test.player", displayName: "Player")])
        m.setOutputDevice(bundleID: "test.player", uid: h.headphones.uid, name: h.headphones.name)
        m.setDeviceHidden(true, uid: h.headphones.uid, direction: .output)
        h.system.deviceList = [h.speakers]
        m.refresh()
        XCTAssertEqual(m.rows.first?.fallbackNote, "Using system output until Headphones returns.")
        XCTAssertEqual(h.engine.applied.last?.first?.outputDeviceUID, h.speakers.uid)
        XCTAssertEqual(m.deviceVisibilityItems(.output).first { $0.uid == h.headphones.uid }?.isConnected, false)
        XCTAssertEqual(m.appOutputDevices(for: m.rows[0]).first { $0.uid == h.headphones.uid }?.name, "Headphones (hidden, unavailable)")
        m.setDeviceHidden(false, uid: h.headphones.uid, direction: .output)
        XCTAssertNil(m.deviceVisibilityItems(.output).first { $0.uid == h.headphones.uid })
        XCTAssertEqual(h.store.load()["test.player"]?.outputDeviceUID, h.headphones.uid)
        h.system.deviceList = [h.speakers, h.headphones]
        m.refresh()
        XCTAssertTrue(m.visibleOutputControls.contains { $0.uid == h.headphones.uid })
        XCTAssertEqual(h.engine.applied.last?.first?.outputDeviceUID, h.headphones.uid)
    }

    func testRestorationIsOptInIndependentAndRespectsManualSelection() {
        let h = Harness()
        h.system.deviceList = [h.speakers, h.headphones]
        h.system.defaultUID = h.speakers.uid
        h.system.microphones = [.init(uid: "mic1", name: "Mic One", isDefault: true),
                               .init(uid: "mic2", name: "Mic Two", isDefault: false)]
        let m = h.makeModel()
        h.system.defaultUID = h.headphones.uid
        h.system.externallySelectInput("mic2")
        m.refresh()
        h.clock.advance(5); m.refresh()
        XCTAssertTrue(h.system.outputRequests.isEmpty)
        XCTAssertTrue(h.system.inputRequests.isEmpty)
        m.setRestorationEnabled(true, direction: .output)
        XCTAssertEqual(m.restorationTarget(.output)?.uid, h.headphones.uid)
        XCTAssertNil(m.restorationTarget(.input))
        h.system.defaultUID = h.speakers.uid
        h.system.externallySelectInput("mic1")
        m.refresh()
        XCTAssertTrue(h.system.outputRequests.isEmpty)
        h.clock.advance(1.1); m.refresh()
        XCTAssertEqual(h.system.outputRequests, [h.headphones.uid])
        XCTAssertTrue(h.system.inputRequests.isEmpty)
        m.setRestorationEnabled(true, direction: .input)
        h.system.externallySelectInput("mic2")
        m.refresh(); h.clock.advance(1.1); m.refresh()
        XCTAssertEqual(h.system.inputRequests, ["mic1"])
        m.setSystemOutputDevice(uid: h.speakers.uid)
        XCTAssertNil(m.restorationTarget(.output))
        XCTAssertEqual(m.restorationTarget(.input)?.uid, "mic1")
        XCTAssertEqual(h.system.outputRequests, [h.headphones.uid, h.speakers.uid])
        h.clock.advance(10); m.refresh()
        XCTAssertEqual(h.system.outputRequests.count, 2)
        m.setSystemInputDevice(uid: "mic2")
        XCTAssertNil(m.restorationTarget(.input))
        XCTAssertEqual(h.system.inputRequests, ["mic1", "mic2"])
        XCTAssertNil(h.store.loadCustomization().preferredInput)
        XCTAssertNil(h.store.loadCustomization().preferredOutput)
    }

    func testRestorationBoundedAcrossSuccessfulExternalFightsAndRetry() {
        let h = Harness()
        h.system.deviceList = [h.speakers, h.headphones]
        h.system.defaultUID = h.speakers.uid
        let m = h.makeModel()
        m.setRestorationEnabled(true, direction: .output)
        for _ in 0..<4 {
            h.system.defaultUID = h.headphones.uid
            m.refresh(); h.clock.advance(5); m.refresh()
        }
        XCTAssertEqual(h.system.outputRequests, Array(repeating: h.speakers.uid, count: 3))
        XCTAssertTrue(m.restorationMessages[.output]?.contains("Paused after 3 attempts") == true)
        h.clock.advance(60); m.refresh()
        XCTAssertEqual(h.system.outputRequests.count, 3)
        m.retryRestoration(.output)
        h.clock.advance(5); m.refresh()
        XCTAssertEqual(h.system.outputRequests.count, 4)
        XCTAssertEqual(h.system.defaultUID, h.speakers.uid)
    }

    func testRestorationMissingReadOnlyRemovedAndSleepDoNotFight() {
        let h = Harness()
        h.system.deviceList = [h.speakers, h.headphones]
        h.system.defaultUID = h.speakers.uid
        h.system.microphones = [.init(uid: "fixed", name: "Fixed", isDefault: true, canSetDefault: false)]
        let m = h.makeModel()
        XCTAssertFalse(m.canEnableRestoration(.input))
        m.setRestorationEnabled(true, direction: .input)
        XCTAssertNil(m.restorationTarget(.input))
        m.setRestorationEnabled(true, direction: .output)
        h.system.deviceList = [h.headphones]
        h.system.defaultUID = h.headphones.uid
        m.refresh(); h.clock.advance(5); m.refresh()
        XCTAssertTrue(h.system.outputRequests.isEmpty)
        m.handleSleep()
        h.system.deviceList = [h.headphones, h.speakers]
        h.clock.advance(30); m.refresh()
        XCTAssertTrue(h.system.outputRequests.isEmpty)
        m.handleWake()
        XCTAssertTrue(h.system.outputRequests.isEmpty)
        h.clock.advance(1.1); m.refresh()
        XCTAssertEqual(h.system.outputRequests, [h.speakers.uid])
        m.setRestorationEnabled(false, direction: .output)
        h.system.defaultUID = h.headphones.uid
        h.clock.advance(5); m.refresh()
        XCTAssertEqual(h.system.outputRequests.count, 1)
    }

    func testUnverifiedOutputCapabilityDoesNotOptIntoRestorationOrBlockExplicitAttempt() {
        let h = Harness()
        let uncertain = OutputDeviceSnapshot(uid: "uncertain", name: "Uncertain", canSetDefault: false)
        h.system.deviceList = [h.speakers, uncertain]
        h.system.defaultUID = uncertain.uid
        let m = h.makeModel()
        XCTAssertFalse(m.canEnableRestoration(.output))
        m.setRestorationEnabled(true, direction: .output)
        XCTAssertNil(m.restorationTarget(.output))
        m.setSystemOutputDevice(uid: h.speakers.uid)
        XCTAssertEqual(h.system.outputRequests, [h.speakers.uid])
        // The driver can reject an explicit attempt, but discovery must not
        // promote an unverified capability to automatic writes.
        m.setSystemOutputDevice(uid: uncertain.uid)
        XCTAssertEqual(h.system.outputRequests, [h.speakers.uid, uncertain.uid])
        XCTAssertEqual(h.system.defaultUID, h.speakers.uid)
    }

    func testRestoreFailureIsBoundedAndOtherDirectionUnaffected() {
        let h = Harness()
        h.system.deviceList = [h.speakers, h.headphones]
        h.system.defaultUID = h.speakers.uid
        let m = h.makeModel()
        m.setRestorationEnabled(true, direction: .output)
        h.system.failOutputSelection = true
        h.system.defaultUID = h.headphones.uid
        m.refresh()
        for _ in 0..<5 { h.clock.advance(5); m.refresh() }
        XCTAssertEqual(h.system.outputRequests.count, 3)
        XCTAssertEqual(h.system.defaultUID, h.headphones.uid)
        XCTAssertTrue(h.system.inputRequests.isEmpty)
        XCTAssertNotNil(m.restorationTarget(.output))
    }

    func testUnlockRevokesQueuedAutomaticRestoreBeforeSetterEntry() async {
        let h = Harness()
        h.system.deviceList = [h.speakers, h.headphones]
        h.system.defaultUID = h.speakers.uid
        let m = h.makeModel(queue: DispatchQueue(label: "test.audio.restore.revocation"))
        let initial = expectation(description: "initial synthetic devices")
        let first = m.$systemOutput.sink { if $0.outputDeviceUID == h.speakers.uid { initial.fulfill() } }
        await fulfillment(of: [initial], timeout: 2)
        first.cancel()
        m.setRestorationEnabled(true, direction: .output)
        h.system.defaultUID = h.headphones.uid
        let mismatch = expectation(description: "first mismatch observed")
        let second = m.$restorationMessages.sink { if $0[.output]?.hasPrefix("Waiting to restore") == true { mismatch.fulfill() } }
        m.refresh()
        await fulfillment(of: [mismatch], timeout: 2)
        second.cancel()
        let entered = expectation(description: "queued restoration preflight")
        let release = DispatchSemaphore(value: 0)
        h.system.onOutputAvailability = {
            entered.fulfill()
            XCTAssertEqual(release.wait(timeout: .now() + 2), .success)
        }
        h.clock.advance(2); m.refresh()
        await fulfillment(of: [entered], timeout: 2)
        m.setRestorationEnabled(false, direction: .output)
        release.signal()
        await stop(m)
        XCTAssertTrue(h.system.outputRequests.isEmpty)
        XCTAssertEqual(h.system.defaultUID, h.headphones.uid)
        XCTAssertNil(m.restorationTarget(.output))
    }

    /// Offscreen QA only, opted in by the private test runner. No app entrypoint,
    /// real system/engine, microphone visibility, or login registration is used.
    func testVisualFixtureRendersSettingsAndActiveMixerWithoutHardware() throws {
        guard let destination = ProcessInfo.processInfo.environment["SOUNDPANE_QA_DIR"] else {
            throw XCTSkip("Private offscreen visual QA is not requested")
        }
        let h = Harness()
        h.system.deviceList = [h.speakers, h.headphones,
                               .init(uid: "virtual", name: "Virtual Loopback", isVirtual: true)]
        h.system.defaultUID = h.speakers.uid
        h.system.microphones = [.init(uid: "mic", name: "Built-in Microphone", isDefault: true, volume: 0.6),
                               .init(uid: "virtual", name: "Virtual Input", isDefault: false)]
        h.system.processList = [h.playing("test.fixture.player", "Fixture Player")]
        let fakeLogin = LaunchAtLogin.Service(status: { .notRegistered }, register: { XCTFail("No registration") }, unregister: { XCTFail("No unregister") })
        let m = h.makeModel(pinned: [.init(bundleID: "test.fixture.idle", displayName: "Idle Pin")], loginItem: fakeLogin)
        m.setDeviceHidden(true, uid: "virtual", direction: .output)
        m.setDeviceHidden(true, uid: "virtual", direction: .input)
        m.setRestorationEnabled(true, direction: .output)
        m.setActiveAppsOnly(true)
        let suite = "SoundpaneIssue10Visual.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        defaults.set(true, forKey: MixerSectionPreference.showOutput)
        defaults.set(true, forKey: MixerSectionPreference.showInput)
        defaults.set(false, forKey: MixerSectionPreference.collapseInput)
        let folder = URL(fileURLWithPath: destination, isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let app = NSApplication.shared
        _ = app
        func render<V: View>(_ root: V, width: CGFloat, height: CGFloat, name: String, dark: Bool) throws {
            let hosted = NSHostingView(rootView: root.defaultAppStorage(defaults).environment(\.colorScheme, dark ? .dark : .light))
            let rect = NSRect(x: 0, y: 0, width: width, height: height)
            hosted.frame = rect
            let window = NSWindow(contentRect: rect, styleMask: [.borderless], backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
            window.contentView = hosted
            hosted.layoutSubtreeIfNeeded()
            hosted.displayIfNeeded()
            let image = try XCTUnwrap(hosted.bitmapImageRepForCachingDisplay(in: hosted.bounds))
            hosted.cacheDisplay(in: hosted.bounds, to: image)
            let png = try XCTUnwrap(image.representation(using: .png, properties: [:]))
            XCTAssertGreaterThan(png.count, 1000)
            try png.write(to: folder.appendingPathComponent(name + ".png"))
            window.contentView = nil
            window.close()
        }
        try render(SettingsPanel(model: m, initialPage: .devices), width: 900, height: 900, name: "device-settings-dark", dark: true)
        try render(SettingsPanel(model: m, initialPage: .devices), width: 900, height: 900, name: "device-settings-light", dark: false)
        try render(MenuBarPanel(model: m), width: ControlCenterMetrics.panelWidth, height: 540, name: "active-mixer-dark", dark: true)
        XCTAssertEqual(m.rows.map(\.bundleID), ["test.fixture.player"])
        XCTAssertTrue(h.system.outputRequests.isEmpty)
        XCTAssertTrue(h.system.inputRequests.isEmpty)
        XCTAssertTrue(h.engine.applied.flatMap { $0 }.isEmpty)
    }

    func testAutomaticOutputSkipsIfCompetingDefaultChangesDuringTargetProbe() {
        let h = Harness()
        let third = OutputDeviceSnapshot(uid: "third", name: "Third")
        h.system.deviceList = [h.speakers, h.headphones, third]
        h.system.defaultUID = h.speakers.uid
        let m = h.makeModel()
        m.setRestorationEnabled(true, direction: .output)
        h.system.defaultUID = h.headphones.uid
        m.refresh()
        h.system.onOutputAvailability = {
            h.system.defaultUID = third.uid
            h.system.onOutputAvailability = nil
        }
        h.clock.advance(1.1); m.refresh()
        XCTAssertTrue(h.system.outputRequests.isEmpty)
        XCTAssertEqual(m.systemOutput.outputDeviceUID, third.uid)
        h.clock.advance(5); m.refresh()
        XCTAssertEqual(h.system.outputRequests, [h.speakers.uid])
    }

    func testAutomaticInputSkipsIfCompetingDefaultChangesDuringTargetProbe() {
        let h = Harness()
        h.system.microphones = [.init(uid: "a", name: "First", isDefault: true),
                               .init(uid: "b", name: "Second", isDefault: false),
                               .init(uid: "c", name: "Third", isDefault: false)]
        let m = h.makeModel()
        m.setRestorationEnabled(true, direction: .input)
        h.system.externallySelectInput("b")
        m.refresh()
        var reads = 0
        h.system.afterInputDevicesRead = {
            reads += 1
            if reads == 2 {
                h.system.externallySelectInput("c")
                h.system.afterInputDevicesRead = nil
            }
        }
        h.clock.advance(1.1); m.refresh()
        XCTAssertTrue(h.system.inputRequests.isEmpty)
        XCTAssertEqual(m.inputDevices.first(where: \.isDefault)?.uid, "c")
        h.clock.advance(5); m.refresh()
        XCTAssertEqual(h.system.inputRequests, ["a"])
    }

    func testCannotEnableRestorationAgainstPreSleepSnapshotWhileWakeRefreshBlocked() async {
        let h = Harness()
        h.system.deviceList = [h.speakers, h.headphones]
        h.system.defaultUID = h.speakers.uid
        let m = h.makeModel(queue: DispatchQueue(label: "test.audio.wake.restoration"))
        let initial = expectation(description: "initial synthetic devices")
        let first = m.$systemOutput.sink { if $0.outputDeviceUID == h.speakers.uid { initial.fulfill() } }
        await fulfillment(of: [initial], timeout: 2)
        first.cancel()
        m.handleSleep()
        h.system.defaultUID = h.headphones.uid
        let entered = expectation(description: "wake refresh blocked")
        let release = DispatchSemaphore(value: 0)
        h.system.readProcesses = {
            entered.fulfill()
            XCTAssertEqual(release.wait(timeout: .now() + 2), .success)
            return []
        }
        m.handleWake()
        await fulfillment(of: [entered], timeout: 2)
        XCTAssertEqual(m.systemOutput.outputDeviceUID, h.speakers.uid)
        XCTAssertFalse(m.canEnableRestoration(.output))
        m.setRestorationEnabled(true, direction: .output)
        XCTAssertNil(m.restorationTarget(.output))
        let fresh = expectation(description: "post-wake default accepted")
        let token = m.$systemOutput.sink { if $0.outputDeviceUID == h.headphones.uid { fresh.fulfill() } }
        release.signal()
        await fulfillment(of: [fresh], timeout: 2)
        token.cancel()
        h.system.readProcesses = nil
        XCTAssertTrue(m.canEnableRestoration(.output))
        m.setRestorationEnabled(true, direction: .output)
        XCTAssertEqual(m.restorationTarget(.output)?.uid, h.headphones.uid)
        await stop(m)
        XCTAssertTrue(h.system.outputRequests.isEmpty)
    }

    func testCannotEnableRestorationAgainstStaleDefaultDuringManualChange() async {
        let h = Harness()
        h.system.deviceList = [h.speakers, h.headphones]
        h.system.defaultUID = h.speakers.uid
        let m = h.makeModel(queue: DispatchQueue(label: "test.audio.manual.default"))
        let initial = expectation(description: "initial synthetic devices")
        let first = m.$systemOutput.sink { if $0.outputDeviceUID == h.speakers.uid { initial.fulfill() } }
        await fulfillment(of: [initial], timeout: 2)
        first.cancel()
        let entered = expectation(description: "manual change entered")
        let release = DispatchSemaphore(value: 0)
        h.system.onSetOutput = {
            entered.fulfill()
            XCTAssertEqual(release.wait(timeout: .now() + 2), .success)
        }
        m.setSystemOutputDevice(uid: h.headphones.uid)
        await fulfillment(of: [entered], timeout: 2)
        XCTAssertFalse(m.canEnableRestoration(.output))
        m.setRestorationEnabled(true, direction: .output)
        XCTAssertNil(m.restorationTarget(.output))
        let finished = expectation(description: "manual choice observed in new snapshot")
        let token = m.$pendingManualDefaultDirections.dropFirst().sink { if !$0.contains(.output) { finished.fulfill() } }
        release.signal()
        await fulfillment(of: [finished], timeout: 2)
        token.cancel()
        XCTAssertTrue(m.canEnableRestoration(.output))
        m.setRestorationEnabled(true, direction: .output)
        XCTAssertEqual(m.restorationTarget(.output)?.uid, h.headphones.uid)
        await stop(m)
        XCTAssertEqual(h.system.outputRequests, [h.headphones.uid])
    }

    func testRestorePermitRevokedBeforeSetterAndOneUse() {
        let revoked = DefaultRestorePermit()
        revoked.cancel()
        XCTAssertFalse(revoked.take())
        let allowed = DefaultRestorePermit()
        XCTAssertTrue(allowed.take())
        XCTAssertFalse(allowed.take())
    }

    func testMixerPreferencesSurviveRelaunchWithoutRoutingChanges() {
        let h = Harness()
        h.system.deviceList = [h.speakers, h.headphones]
        h.system.defaultUID = h.speakers.uid
        let pin = PinnedApp(bundleID: "test.idle", displayName: "Idle")
        let m = h.makeModel(pinned: [pin])
        m.setDeviceHidden(true, uid: h.headphones.uid, direction: .output)
        m.setActiveAppsOnly(true)
        m.setRestorationEnabled(true, direction: .output)
        m.shutdown()
        let reloaded = h.makeModel()
        XCTAssertTrue(reloaded.mixerCustomization.activeAppsOnly)
        XCTAssertEqual(reloaded.restorationTarget(.output)?.uid, h.speakers.uid)
        XCTAssertFalse(reloaded.visibleOutputControls.contains { $0.uid == h.headphones.uid })
        XCTAssertEqual(reloaded.pinnedApps, [pin])
        XCTAssertTrue(h.system.outputRequests.isEmpty)
        XCTAssertTrue(h.system.inputRequests.isEmpty)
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
    func advance(_ seconds: TimeInterval) { date = date.addingTimeInterval(seconds) }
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

    var afterInputDevicesRead: (() -> Void)?

    func inputDevices() -> [InputDeviceSnapshot] {
        let captured = microphones
        afterInputDevicesRead?()
        return captured
    }

    func defaultInputUID() -> String? { microphones.first(where: \.isDefault)?.uid }

    func externallySelectInput(_ uid: String) {
        microphones = microphones.map {
            .init(uid: $0.uid, name: $0.name, isDefault: $0.uid == uid, volume: $0.volume,
                  canControlVolume: $0.canControlVolume, canSetDefault: $0.canSetDefault)
        }
    }

    func setDefaultInputDevice(uid: String) -> Bool {
        inputRequests.append(uid)
        guard !failInputSelection, microphones.contains(where: { $0.uid == uid && $0.canSetDefault }) else { return false }
        externallySelectInput(uid)
        return true
    }

    func setInputDeviceVolume(uid: String, volume: Double) -> Bool {
        inputGainRequests.append((uid, volume))
        guard !rejectInputGain,
              let index = microphones.firstIndex(where: { $0.uid == uid && $0.canControlVolume }) else { return false }
        microphones[index].volume = volume
        return true
    }


    var onOutputAvailability: (() -> Void)?

    func outputDeviceIsAvailable(uid: String) -> Bool {
        onOutputAvailability?()
        return deviceList.contains(where: { $0.uid == uid })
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

    var outputRequests: [String] = []
    var failOutputSelection = false
    var onSetOutput: (() -> Void)?

    func setDefaultOutputDevice(uid: String) -> Bool {
        onSetOutput?()
        outputRequests.append(uid)
        guard !failOutputSelection, deviceList.contains(where: { $0.uid == uid && $0.canSetDefault }) else { return false }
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
