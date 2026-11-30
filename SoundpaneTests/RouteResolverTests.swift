import XCTest

final class RouteResolverTests: XCTestCase {
    private let speakers = OutputDeviceSnapshot(uid: "speakers", name: "Speakers")
    private let headphones = OutputDeviceSnapshot(uid: "headphones", name: "Headphones")

    func testPassthroughIsNotIntercepted() {
        let resolution = RouteResolver.resolve(
            setting: .passthrough,
            devices: [speakers],
            defaultOutputUID: speakers.uid
        )
        XCTAssertFalse(resolution.shouldIntercept)
        XCTAssertNil(resolution.fallbackNote)
    }

    func testPassthroughCanBeTappedForLivePinnedMetering() {
        let resolution = RouteResolver.resolve(
            setting: .passthrough,
            devices: [speakers],
            defaultOutputUID: speakers.uid,
            tapPassthroughWhileActive: true
        )
        XCTAssertTrue(resolution.shouldIntercept)
        XCTAssertEqual(resolution.gain, 1)
        XCTAssertEqual(resolution.outputDeviceUID, speakers.uid)
    }

    func testVolumeUsesTheSystemOutput() {
        let setting = AppAudioSetting(volume: 0.4, isMuted: false, outputDeviceUID: nil, outputDeviceName: nil)
        let resolution = RouteResolver.resolve(setting: setting, devices: [speakers, headphones], defaultOutputUID: speakers.uid)
        XCTAssertTrue(resolution.shouldIntercept)
        XCTAssertEqual(resolution.gain, setting.gain)
        XCTAssertEqual(resolution.outputDeviceUID, speakers.uid)
        XCTAssertNil(resolution.fallbackNote)
    }

    func testMuteInterceptsAtSilence() {
        let setting = AppAudioSetting(volume: 1, isMuted: true, outputDeviceUID: nil, outputDeviceName: nil)
        let resolution = RouteResolver.resolve(setting: setting, devices: [speakers], defaultOutputUID: speakers.uid)
        XCTAssertTrue(resolution.shouldIntercept)
        XCTAssertEqual(resolution.gain, 0)
    }

    func testChosenDeviceStaysWhenHALStillReportsIt() {
        let setting = AppAudioSetting(volume: 1, isMuted: false, outputDeviceUID: headphones.uid, outputDeviceName: headphones.name)
        let resolution = RouteResolver.resolve(
            setting: setting,
            devices: [speakers],
            defaultOutputUID: speakers.uid,
            isOutputAvailable: { $0 == self.headphones.uid }
        )
        XCTAssertEqual(resolution.outputDeviceUID, headphones.uid)
        XCTAssertNil(resolution.fallbackNote)
    }

    func testChosenDeviceIsUsedWhenPresent() {
        let setting = AppAudioSetting(volume: 1, isMuted: false, outputDeviceUID: headphones.uid, outputDeviceName: headphones.name)
        let resolution = RouteResolver.resolve(setting: setting, devices: [speakers, headphones], defaultOutputUID: speakers.uid)
        XCTAssertEqual(resolution.outputDeviceUID, headphones.uid)
        XCTAssertNil(resolution.fallbackNote)
        XCTAssertEqual(resolution.gain, 1)
    }

    func testMissingDeviceFallsBackWithoutForgettingIt() {
        let setting = AppAudioSetting(volume: 0.4, isMuted: false, outputDeviceUID: headphones.uid, outputDeviceName: headphones.name)
        let resolution = RouteResolver.resolve(setting: setting, devices: [speakers], defaultOutputUID: speakers.uid)
        XCTAssertTrue(resolution.shouldIntercept)
        XCTAssertEqual(resolution.outputDeviceUID, speakers.uid)
        XCTAssertEqual(resolution.fallbackNote, "Using system output until Headphones returns.")
        XCTAssertEqual(setting.outputDeviceUID, headphones.uid)
    }

    func testMissingDefaultNamesTheDeviceItActuallyUses() {
        let setting = AppAudioSetting(volume: 0.4, isMuted: false, outputDeviceUID: headphones.uid, outputDeviceName: headphones.name)
        let resolution = RouteResolver.resolve(setting: setting, devices: [speakers], defaultOutputUID: "unplugged-default")
        XCTAssertEqual(resolution.outputDeviceUID, speakers.uid)
        XCTAssertEqual(resolution.fallbackNote, "Using Speakers until Headphones returns.")
    }

    func testPickerShowsEffectiveOutputWhileSavedDeviceIsAway() {
        let setting = AppAudioSetting(volume: 1, isMuted: false, outputDeviceUID: headphones.uid, outputDeviceName: headphones.name)
        let resolution = RouteResolver.resolve(setting: setting, devices: [speakers], defaultOutputUID: speakers.uid)
        XCTAssertEqual(
            RouteResolver.pickerSelection(setting: setting, devices: [speakers], resolution: resolution),
            speakers.uid
        )
        XCTAssertEqual(
            RouteResolver.pickerSelection(
                setting: setting,
                devices: [speakers, headphones],
                resolution: RouteResolver.resolve(setting: setting, devices: [speakers, headphones], defaultOutputUID: speakers.uid)
            ),
            headphones.uid
        )
    }

    func testNoDevicesDoesNotIntercept() {
        let setting = AppAudioSetting(volume: 0.4, isMuted: false, outputDeviceUID: nil, outputDeviceName: nil)
        let resolution = RouteResolver.resolve(setting: setting, devices: [], defaultOutputUID: nil)
        XCTAssertFalse(resolution.shouldIntercept)
        XCTAssertEqual(resolution.fallbackNote, "No output device is available.")
    }

    func testBoostAboveUnityIntercepts() {
        let setting = AppAudioSetting(volume: 1.5, isMuted: false, outputDeviceUID: nil, outputDeviceName: nil)
        let resolution = RouteResolver.resolve(setting: setting, devices: [speakers], defaultOutputUID: speakers.uid)
        XCTAssertTrue(resolution.shouldIntercept)
        XCTAssertEqual(resolution.gain, 1.5, accuracy: 0.001)
        XCTAssertFalse(setting.isPassthrough)
    }

    func testSettingClampsVolumeAndClearsBlankDevice() {
        let setting = AppAudioSetting(volume: 4, isMuted: false, outputDeviceUID: "  ", outputDeviceName: "Ignored")
        XCTAssertEqual(setting.volume, 2)
        XCTAssertNil(setting.outputDeviceUID)
        XCTAssertFalse(setting.isPassthrough)
        XCTAssertEqual(AppAudioSetting(volume: .nan, isMuted: false, outputDeviceUID: nil, outputDeviceName: nil).volume, 1)
        XCTAssertEqual(AppAudioSetting(volume: -1, isMuted: false, outputDeviceUID: nil, outputDeviceName: nil).volume, 0)
    }
}
