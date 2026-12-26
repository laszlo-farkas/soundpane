import XCTest

final class SettingsStoreTests: XCTestCase {
    func testRoundTripDropsPassthroughAndKeepsDeviceName() {
        let memory = MemoryStore()
        let store = SettingsStore(storage: memory)
        store.save([
            "com.spotify.client": AppAudioSetting(volume: 0.4, isMuted: false, outputDeviceUID: nil, outputDeviceName: nil),
            "us.zoom.xos": AppAudioSetting(volume: 1, isMuted: true, outputDeviceUID: "headphones", outputDeviceName: "Headphones"),
            "com.apple.Music": .passthrough,
        ])

        let loaded = SettingsStore(storage: memory).load()
        XCTAssertEqual(loaded["com.spotify.client"]?.volume, 0.4)
        XCTAssertEqual(loaded["us.zoom.xos"], AppAudioSetting(volume: 1, isMuted: true, outputDeviceUID: "headphones", outputDeviceName: "Headphones"))
        XCTAssertNil(loaded["com.apple.Music"])
    }

    func testCorruptEntryIsSkipped() {
        let payload = """
        {
          "com.spotify.client": {"volume": 0.25, "isMuted": false, "outputDeviceUID": "speakers"},
          "broken": "not-an-object",
          "com.apple.Music": {"volume": 8, "isMuted": false}
        }
        """.data(using: .utf8)
        let memory = MemoryStore()
        memory.setData(payload, forKey: SettingsStore.storageKey)
        let loaded = SettingsStore(storage: memory).load()
        XCTAssertEqual(loaded["com.spotify.client"]?.volume, 0.25)
        XCTAssertEqual(loaded["com.spotify.client"]?.outputDeviceUID, "speakers")
        XCTAssertNil(loaded["broken"])
        XCTAssertEqual(loaded["com.apple.Music"]?.volume, 2)
    }

    func testInvalidDocumentLoadsAsEmpty() {
        let memory = MemoryStore()
        memory.setData(Data("not json".utf8), forKey: SettingsStore.storageKey)
        XCTAssertTrue(SettingsStore(storage: memory).load().isEmpty)
    }

    func testPinnedAppsRoundTrip() {
        let memory = MemoryStore()
        let store = SettingsStore(storage: memory)
        let pins = [
            PinnedApp(bundleID: "com.spotify.client", displayName: "Spotify"),
            PinnedApp(bundleID: "com.apple.Music", displayName: "Music"),
        ]
        store.savePinned(pins)
        XCTAssertEqual(SettingsStore(storage: memory).loadPinned(), pins)
    }

    func testMixerCustomizationDefaultsAndDirectionIsolation() {
        let memory = MemoryStore()
        let store = SettingsStore(storage: memory)
        XCTAssertEqual(store.loadCustomization(), MixerCustomization())
        var preferences = MixerCustomization()
        preferences.activeAppsOnly = true
        preferences.setHidden(true, device: .init(uid: "shared", name: "Output"), direction: .output)
        preferences.setPreferred(.init(uid: "mic", name: "Microphone"), direction: .input)
        store.saveCustomization(preferences)
        XCTAssertEqual(SettingsStore(storage: memory).loadCustomization(), preferences)
        XCTAssertNil(store.loadCustomization().preferredOutput)
        XCTAssertTrue(store.loadCustomization().hiddenInputs.isEmpty)
        memory.setData(Data("invalid".utf8), forKey: SettingsStore.customizationKey)
        XCTAssertEqual(store.loadCustomization(), MixerCustomization())
    }

    func testUserDefaultsRoundTrip() {
        let suite = "SoundpaneTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = SettingsStore(storage: UserDefaultsStore(defaults: defaults))
        let setting = AppAudioSetting(volume: 0.4, isMuted: false, outputDeviceUID: "headphones", outputDeviceName: "Headphones")
        store.save(["com.spotify.client": setting])
        XCTAssertEqual(SettingsStore(storage: UserDefaultsStore(defaults: defaults)).load()["com.spotify.client"], setting)
    }
}
