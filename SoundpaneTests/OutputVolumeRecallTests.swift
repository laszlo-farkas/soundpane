import XCTest

final class OutputVolumeRecallTests: XCTestCase {
    override func tearDown() {
        UserDefaults.standard.removeObject(forKey: "outputVolumeRecall")
        super.tearDown()
    }

    func testRestorePrefersCurrentVolume() {
        OutputVolumeRecall.remember(uid: "bt", volume: 0.6)
        XCTAssertEqual(OutputVolumeRecall.restoreTarget(uid: "bt", current: 0.4), 0.4, accuracy: 0.0001)
    }

    func testRestoreUsesRecallWhenCurrentIsSilent() {
        OutputVolumeRecall.remember(uid: "bt", volume: 0.6)
        XCTAssertEqual(OutputVolumeRecall.restoreTarget(uid: "bt", current: 0), 0.6, accuracy: 0.0001)
    }

    func testRestoreFallsBackWhenNoRecall() {
        XCTAssertEqual(OutputVolumeRecall.restoreTarget(uid: "new", current: 0), 0.05, accuracy: 0.0001)
    }
}