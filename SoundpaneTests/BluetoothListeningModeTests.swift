import XCTest

final class BluetoothListeningModeTests: XCTestCase {
    func testSupportMaskListsModesInControlCenterOrder() {
        let modes = BluetoothListeningMode.supportedModes(fromSupportMask: 0b011, includeOff: true)
        XCTAssertEqual(modes, [.off, .noiseCancellation, .transparency])
    }

    func testAdaptiveIsIncludedWhenSupported() {
        let modes = BluetoothListeningMode.supportedModes(fromSupportMask: 0b111, includeOff: false)
        XCTAssertEqual(modes, [.noiseCancellation, .transparency, .adaptive])
    }
}