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
            bundleID: SoundpaneIdentity.bundleID,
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

extension ProcessIdentityTests {
    func testInputActivityGroupsHelperAndExcludesSoundpaneAndOutputOnlyApps() {
        let processes: [ProcessSnapshot] = [
            .init(processObjectID: 11, pid: 11, bundleID: "com.example.chat", displayName: "Chat",
                  executableName: "Chat", isProducingAudio: false, isUsingAudioInput: true),
            .init(processObjectID: 12, pid: 12, bundleID: "com.example.chat.helper", displayName: "Chat Helper",
                  executableName: "helper", isProducingAudio: false, isUsingAudioInput: true),
            .init(processObjectID: 13, pid: 13, bundleID: "com.example.music", displayName: "Music",
                  executableName: "Music", isProducingAudio: true),
            .init(processObjectID: 14, pid: 14, bundleID: SoundpaneIdentity.bundleID, displayName: "Soundpane",
                  executableName: "Soundpane", isProducingAudio: false, isUsingAudioInput: true),
            .init(processObjectID: 15, pid: 15, bundleID: nil, displayName: "Soundpane Dev",
                  executableName: "SoundpaneDev", isProducingAudio: false, isUsingAudioInput: true)
        ]
        XCTAssertEqual(ProcessIdentity.inputActivity(processes, ownPID: 15),
                       [InputActivity(id: "com.example.chat", name: "Chat")])
        XCTAssertTrue(ProcessIdentity.inputActivity([], ownPID: 15).isEmpty)
    }

    func testInputMeterMapsOnlyFiniteDecibelsAndClamps() {
        XCTAssertEqual(InputMeter.level(decibels: -.infinity), 0)
        XCTAssertEqual(InputMeter.level(decibels: .nan), 0)
        XCTAssertEqual(InputMeter.level(decibels: -120), 0)
        XCTAssertEqual(InputMeter.level(decibels: -27), 0.5)
        XCTAssertEqual(InputMeter.level(decibels: 0), 1)
        XCTAssertEqual(InputMeter.level(decibels: 3), 1)
    }
}

extension ProcessIdentityTests {
    func testMeterBankPublishesAllExactInputsAndStopsOnClose() {
        let journal = MeterJournal()
        let bank = InputMeterBank { _ in FixtureMeter(journal) }
        let visible = UUID()
        bank.setVisible(epoch: visible, uids: ["usb", "built-in", "unavailable"])
        XCTAssertEqual(bank.queue.sync { bank.read(epoch: visible) }, ["usb": 0.62, "built-in": 0.24])
        XCTAssertEqual(bank.queue.sync { bank.read(epoch: UUID()) }, [:])
        XCTAssertEqual(bank.queue.sync { journal.started }, ["built-in", "unavailable", "usb"])

        bank.setVisible(epoch: visible, uids: ["usb", "unavailable"])
        XCTAssertEqual(bank.queue.sync { bank.read(epoch: visible) }, ["usb": 0.62])
        XCTAssertEqual(bank.queue.sync { journal.stopped }, ["built-in"])
        XCTAssertEqual(bank.queue.sync { journal.started.count }, 3) // no retry loop
        bank.setVisible(epoch: nil, uids: ["usb"])
        XCTAssertEqual(bank.queue.sync { bank.read(epoch: visible) }, [:])
        XCTAssertEqual(bank.queue.sync { journal.stopped }, ["built-in", "usb"])

        let reopened = UUID()
        bank.setVisible(epoch: reopened, uids: ["usb"])
        XCTAssertEqual(bank.queue.sync { bank.read(epoch: reopened) }, ["usb": 0.62])
        XCTAssertEqual(bank.queue.sync { journal.started }, ["built-in", "unavailable", "usb", "usb"])
        bank.setVisible(epoch: nil, uids: [])
        bank.queue.sync {}
    }

    func testDismissalInvalidatesQueuedStartsBeforeCapture() {
        let journal = MeterJournal()
        let bank = InputMeterBank { _ in FixtureMeter(journal) }
        let pause = DispatchSemaphore(value: 0)
        bank.queue.async { pause.wait() }
        bank.setVisible(epoch: UUID(), uids: ["built-in", "usb"])
        bank.setVisible(epoch: nil, uids: [])
        pause.signal()
        XCTAssertTrue(bank.queue.sync { journal.started.isEmpty })
    }
}

private final class MeterJournal {
    var started: [String] = []
    var stopped: [String] = []
}

private final class FixtureMeter: InputMeterSession {
    private let journal: MeterJournal
    private var uid: String?
    init(_ journal: MeterJournal) { self.journal = journal }
    func start(uid: String) -> Bool {
        journal.started.append(uid)
        guard uid != "unavailable" else { return false }
        self.uid = uid
        return true
    }
    func read() -> Double? {
        guard let uid else { return nil }
        return uid == "usb" ? 0.62 : 0.24
    }
    func stop() {
        if let uid { journal.stopped.append(uid) }
        uid = nil
    }
}
