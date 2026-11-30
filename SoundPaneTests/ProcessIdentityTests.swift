import XCTest

final class ProcessIdentityTests: XCTestCase {
    func testStableKeyPrefersBundleID() {
        XCTAssertEqual(
            ProcessIdentity.stableKey(bundleID: "com.spotify.client", executableName: "Spotify", responsibleBundleID: nil),
            "com.spotify.client"
        )
        XCTAssertEqual(
            ProcessIdentity.stableKey(bundleID: "  ", executableName: "afplay", responsibleBundleID: nil),
            "exec:afplay"
        )
        XCTAssertNil(ProcessIdentity.stableKey(bundleID: nil, executableName: "   ", responsibleBundleID: nil))
    }

    func testChromeHelperAndWebKitUseTheParent() {
        XCTAssertEqual(
            ProcessIdentity.stableKey(bundleID: "com.google.Chrome.helper", executableName: "Google Chrome Helper", responsibleBundleID: "com.google.Chrome"),
            "com.google.Chrome"
        )
        XCTAssertEqual(
            ProcessIdentity.stableKey(bundleID: "com.google.Chrome.helper.renderer", executableName: "Google Chrome Helper", responsibleBundleID: nil),
            "com.google.Chrome"
        )
        XCTAssertEqual(
            ProcessIdentity.stableKey(bundleID: "com.apple.WebKit.GPU", executableName: "com.apple.WebKit.GPU", responsibleBundleID: "com.apple.Safari"),
            "com.apple.Safari"
        )
        XCTAssertEqual(
            ProcessIdentity.stableKey(bundleID: "com.apple.WebKit.WebContent", executableName: "WebContent", responsibleBundleID: "com.apple.Safari"),
            "com.apple.Safari"
        )
        XCTAssertEqual(
            ProcessIdentity.stableKey(bundleID: "com.apple.WebKit.GPU", executableName: "com.apple.WebKit.GPU", responsibleBundleID: nil),
            "exec:com.apple.WebKit.GPU"
        )
    }

    func testOwnProcessAndAudioServerAreHidden() {
        XCTAssertFalse(ProcessIdentity.shouldList(
            bundleID: SoundPaneIdentity.bundleID,
            executableName: "Soundpane",
            pid: 10,
            ownPID: 99
        ))
        XCTAssertFalse(ProcessIdentity.shouldList(
            bundleID: "com.example.player",
            executableName: "Player",
            pid: 42,
            ownPID: 42
        ))
        XCTAssertFalse(ProcessIdentity.shouldList(
            bundleID: nil,
            executableName: "coreaudiod",
            pid: 1,
            ownPID: 99
        ))
        XCTAssertTrue(ProcessIdentity.shouldList(
            bundleID: "com.spotify.client",
            executableName: "Spotify",
            pid: 10,
            ownPID: 99
        ))
    }

    func testPreferredMemberSkipsHelpersWhenARealAppIsPresent() {
        let helper = ProcessSnapshot(
            processObjectID: 2,
            pid: 20,
            bundleID: "com.google.Chrome",
            displayName: "Google Chrome Helper",
            executableName: "Google Chrome Helper",
            isProducingAudio: true
        )
        let app = ProcessSnapshot(
            processObjectID: 1,
            pid: 10,
            bundleID: "com.google.Chrome",
            displayName: "Google Chrome",
            executableName: "Google Chrome",
            isProducingAudio: true
        )
        XCTAssertEqual(ProcessIdentity.preferredMember([helper, app])?.pid, 10)
    }
}
