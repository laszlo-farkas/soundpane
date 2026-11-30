import XCTest

final class AudioSessionModelTests: XCTestCase {
    private let speakers = OutputDeviceSnapshot(uid: "speakers", name: "Speakers")
    private let headphones = OutputDeviceSnapshot(uid: "headphones", name: "Headphones")

    func testGroupsProcessesAndRoutesOnlyWhileTheyPlay() {
        let model = AudioSessionModel(pinnedApps: [PinnedApp(bundleID: "com.spotify.client", displayName: "Spotify")])
        let now = Date(timeIntervalSince1970: 1_000)
        model.ingest([
            process(id: 2, pid: 20, bundle: "com.spotify.client", name: "Spotify Helper", playing: true),
            process(id: 1, pid: 10, bundle: "com.spotify.client", name: "Spotify", playing: true),
            process(id: 3, pid: 30, bundle: "us.zoom.xos", name: "zoom.us", playing: false),
        ], now: now)
        model.setVolume(bundleID: "com.spotify.client", volume: 0.4)

        let rows = model.rows(devices: [speakers], defaultOutputUID: speakers.uid, now: now)
        XCTAssertEqual(rows.map(\.bundleID), ["com.spotify.client"])
        XCTAssertEqual(rows.first?.pid, 10)

        let routes = model.routes(devices: [speakers], defaultOutputUID: speakers.uid, now: now)
        XCTAssertEqual(routes, [
            RouteRequest(bundleID: "com.spotify.client", processObjectIDs: [1, 2], gain: rows[0].setting.gain, outputDeviceUID: speakers.uid),
        ])
    }

    func testPinnedAppStaysAfterPlaybackStops() {
        let model = AudioSessionModel(pinnedApps: [PinnedApp(bundleID: "com.spotify.client", displayName: "Spotify")])
        let start = Date(timeIntervalSince1970: 5_000)
        model.ingest([playing("com.spotify.client", "Spotify")], now: start)
        model.ingest([], now: start.addingTimeInterval(10))

        XCTAssertEqual(model.rows(devices: [speakers], defaultOutputUID: speakers.uid, now: start.addingTimeInterval(10)).map(\.bundleID), ["com.spotify.client"])
        XCTAssertTrue(model.routes(devices: [speakers], defaultOutputUID: speakers.uid, now: start.addingTimeInterval(10)).isEmpty)

        let later = start.addingTimeInterval(10 + 181)
        XCTAssertEqual(model.rows(devices: [speakers], defaultOutputUID: speakers.uid, now: later).map(\.bundleID), ["com.spotify.client"])
    }

    func testRouteHoldKeepsRoutingAcrossBriefOutputSilence() {
        let model = AudioSessionModel(pinnedApps: [PinnedApp(bundleID: "com.spotify.client", displayName: "Spotify")])
        let now = Date(timeIntervalSince1970: 5_000)
        model.ingest([playing("com.spotify.client", "Spotify")], now: now)
        model.setOutputDevice(bundleID: "com.spotify.client", uid: headphones.uid, name: headphones.name)
        model.ingest([], now: now.addingTimeInterval(0.2))
        let routes = model.routes(
            devices: [speakers, headphones],
            defaultOutputUID: speakers.uid,
            now: now.addingTimeInterval(0.2),
            isOutputAvailable: { $0 == self.headphones.uid || $0 == self.speakers.uid }
        )
        XCTAssertEqual(routes.first?.outputDeviceUID, headphones.uid)
        XCTAssertFalse(routes.isEmpty)
    }

    func testProcessObjectHoldKeepsSystemOutputRouteAcrossBriefSilence() {
        let model = AudioSessionModel(pinnedApps: [PinnedApp(bundleID: "com.spotify.client", displayName: "Spotify")])
        let now = Date(timeIntervalSince1970: 6_000)
        model.ingest([playing("com.spotify.client", "Spotify")], now: now)
        model.setVolume(bundleID: "com.spotify.client", volume: 0.5)
        model.ingest([], now: now.addingTimeInterval(0.5))
        let routes = model.routes(devices: [speakers], defaultOutputUID: speakers.uid, now: now.addingTimeInterval(0.5))
        XCTAssertEqual(routes.first?.processObjectIDs, [1])
        XCTAssertEqual(routes.first?.outputDeviceUID, speakers.uid)

        model.ingest([], now: now.addingTimeInterval(1.1))
        XCTAssertTrue(model.routes(devices: [speakers], defaultOutputUID: speakers.uid, now: now.addingTimeInterval(1.1)).isEmpty)
    }

    func testSavedRouteReturnsWhenTheAppPlaysAgain() {
        let model = AudioSessionModel(pinnedApps: [PinnedApp(bundleID: "us.zoom.xos", displayName: "zoom.us")])
        let now = Date(timeIntervalSince1970: 100)
        model.ingest([playing("us.zoom.xos", "zoom.us", id: 4)], now: now)
        model.setOutputDevice(bundleID: "us.zoom.xos", uid: headphones.uid, name: headphones.name)
        model.ingest([], now: now.addingTimeInterval(2.1))
        XCTAssertTrue(model.routes(devices: [speakers, headphones], defaultOutputUID: speakers.uid, now: now.addingTimeInterval(2.1)).isEmpty)

        model.ingest([playing("us.zoom.xos", "zoom.us", id: 9, pid: 90)], now: now.addingTimeInterval(3))
        let routes = model.routes(devices: [speakers, headphones], defaultOutputUID: speakers.uid, now: now.addingTimeInterval(3))
        XCTAssertEqual(routes.first?.processObjectIDs, [9])
        XCTAssertEqual(routes.first?.outputDeviceUID, headphones.uid)
        XCTAssertEqual(routes.first?.gain, 1)
    }

    func testMissingDeviceFallsBackAndReturns() {
        let model = AudioSessionModel(pinnedApps: [PinnedApp(bundleID: "us.zoom.xos", displayName: "zoom.us")])
        let now = Date(timeIntervalSince1970: 100)
        model.ingest([playing("us.zoom.xos", "zoom.us")], now: now)
        model.setOutputDevice(bundleID: "us.zoom.xos", uid: headphones.uid, name: headphones.name)

        let away = model.routes(devices: [speakers], defaultOutputUID: speakers.uid, now: now)
        XCTAssertEqual(away.first?.outputDeviceUID, speakers.uid)
        let awayRow = model.rows(devices: [speakers], defaultOutputUID: speakers.uid, now: now).first
        XCTAssertEqual(awayRow?.fallbackNote, "Using system output until Headphones returns.")
        XCTAssertEqual(awayRow?.outputPickerSelection, speakers.uid)
        XCTAssertEqual(model.setting(for: "us.zoom.xos").outputDeviceUID, headphones.uid)

        let back = model.routes(devices: [speakers, headphones], defaultOutputUID: speakers.uid, now: now)
        XCTAssertEqual(back.first?.outputDeviceUID, headphones.uid)
        let backRow = model.rows(devices: [speakers, headphones], defaultOutputUID: speakers.uid, now: now).first
        XCTAssertNil(backRow?.fallbackNote)
        XCTAssertEqual(backRow?.outputPickerSelection, headphones.uid)
    }

    func testRaisingVolumeClearsAppMute() {
        let model = AudioSessionModel()
        let now = Date(timeIntervalSince1970: 8_000)
        model.ingest([playing("com.spotify.client", "Spotify")], now: now)
        model.setMuted(bundleID: "com.spotify.client", isMuted: true)
        model.setVolume(bundleID: "com.spotify.client", volume: 0.35)
        XCTAssertFalse(model.setting(for: "com.spotify.client").isMuted)
        XCTAssertEqual(model.setting(for: "com.spotify.client").volume, 0.35, accuracy: 0.001)
    }

    func testFullScaleSystemOutputIsNotStored() {
        let model = AudioSessionModel()
        model.setVolume(bundleID: "com.spotify.client", volume: 0.4)
        model.setVolume(bundleID: "com.spotify.client", volume: 1)
        XCTAssertTrue(model.settings.isEmpty)
        XCTAssertTrue(model.setting(for: "com.spotify.client").isPassthrough)
    }

    func testResetClearsSettings() {
        let model = AudioSessionModel(pinnedApps: [PinnedApp(bundleID: "com.spotify.client", displayName: "Spotify")])
        let now = Date(timeIntervalSince1970: 100)
        model.ingest([playing("com.spotify.client", "Spotify")], now: now)
        model.setMuted(bundleID: "com.spotify.client", isMuted: true)
        model.resetAll()
        XCTAssertTrue(model.settings.isEmpty)
        let routes = model.routes(devices: [speakers], defaultOutputUID: speakers.uid, now: now)
        XCTAssertEqual(routes.count, 1)
        XCTAssertEqual(routes[0].bundleID, "com.spotify.client")
        XCTAssertEqual(routes[0].gain, 1)
    }

    func testHelpersRouteAndSaveAsTheParent() {
        let model = AudioSessionModel(pinnedApps: [
            PinnedApp(bundleID: "com.google.Chrome", displayName: "Chrome"),
            PinnedApp(bundleID: "com.apple.Safari", displayName: "Safari"),
        ])
        let now = Date(timeIntervalSince1970: 2_000)
        model.ingest([
            process(id: 1, pid: 10, bundle: "com.google.Chrome.helper", name: "Google Chrome Helper", playing: true, responsible: "com.google.Chrome"),
            process(id: 2, pid: 11, bundle: "com.google.Chrome.helper", name: "Google Chrome Helper (Renderer)", playing: true, responsible: "com.google.Chrome"),
            process(id: 3, pid: 12, bundle: "com.apple.WebKit.GPU", name: "Safari Graphics and Media", playing: true, responsible: "com.apple.Safari"),
        ], now: now)
        model.setVolume(bundleID: "com.google.Chrome", volume: 0.4)
        model.setVolume(bundleID: "com.apple.Safari", volume: 0.5)

        let routes = model.routes(devices: [speakers], defaultOutputUID: speakers.uid, now: now)
        XCTAssertEqual(routes.map(\.bundleID), ["com.apple.Safari", "com.google.Chrome"])
        XCTAssertEqual(routes.first { $0.bundleID == "com.google.Chrome" }?.processObjectIDs, [1, 2])
        XCTAssertEqual(routes.first { $0.bundleID == "com.apple.Safari" }?.processObjectIDs, [3])
        XCTAssertEqual(model.settings["com.google.Chrome"]?.volume, 0.4)
        XCTAssertEqual(model.settings["com.apple.Safari"]?.volume, 0.5)
        XCTAssertNil(model.settings["com.google.Chrome.helper"])
        XCTAssertNil(model.settings["com.apple.WebKit.GPU"])
        XCTAssertEqual(model.rows(devices: [speakers], defaultOutputUID: speakers.uid, now: now).map(\.bundleID), ["com.google.Chrome", "com.apple.Safari"])
    }

    func testOwnBundleIsIgnored() {
        let model = AudioSessionModel()
        model.ingest([
            process(id: 1, pid: 1, bundle: SoundPaneIdentity.bundleID, name: "Soundpane", playing: true),
        ], now: Date())
        XCTAssertTrue(model.rows(devices: [speakers], defaultOutputUID: speakers.uid, now: Date()).isEmpty)
    }

    func testMovePinnedAppsPreservesOrder() {
        let model = AudioSessionModel(pinnedApps: [
            PinnedApp(bundleID: "com.spotify.client", displayName: "Spotify"),
            PinnedApp(bundleID: "com.apple.Music", displayName: "Music"),
        ])
        model.movePinnedApps(from: IndexSet(integer: 0), to: 2)
        XCTAssertEqual(model.pinnedApps.map(\.bundleID), ["com.apple.Music", "com.spotify.client"])
    }

    func testPinnedAppsShowWhenNothingIsPlaying() {
        let model = AudioSessionModel(pinnedApps: [
            PinnedApp(bundleID: "com.spotify.client", displayName: "Spotify"),
            PinnedApp(bundleID: "com.apple.Music", displayName: "Music"),
        ])
        let rows = model.rows(devices: [speakers], defaultOutputUID: speakers.uid, now: Date())
        XCTAssertEqual(rows.map(\.bundleID), ["com.spotify.client", "com.apple.Music"])
        XCTAssertTrue(rows.allSatisfy(\.isAwaitingAudio))
        XCTAssertTrue(rows.allSatisfy(\.isPinned))
    }

    func testUnpinnedPlayingAppDoesNotAppearInRows() {
        let model = AudioSessionModel(pinnedApps: [
            PinnedApp(bundleID: "com.apple.Music", displayName: "Music"),
        ])
        let now = Date(timeIntervalSince1970: 9_000)
        model.ingest([playing("com.spotify.client", "Spotify")], now: now)
        let rows = model.rows(devices: [speakers], defaultOutputUID: speakers.uid, now: now)
        XCTAssertEqual(rows.map(\.bundleID), ["com.apple.Music"])
    }

    private func playing(_ bundle: String, _ name: String, id: UInt32 = 1, pid: Int32 = 10) -> ProcessSnapshot {
        process(id: id, pid: pid, bundle: bundle, name: name, playing: true)
    }

    private func process(
        id: UInt32,
        pid: Int32,
        bundle: String,
        name: String,
        playing: Bool,
        responsible: String? = nil
    ) -> ProcessSnapshot {
        ProcessSnapshot(
            processObjectID: id,
            pid: pid,
            bundleID: bundle,
            displayName: name,
            executableName: name,
            isProducingAudio: playing,
            responsibleBundleID: responsible
        )
    }
}
