import XCTest

final class OutputDeviceClassifierTests: XCTestCase {
    func testVirtualDeviceNames() {
        XCTAssertTrue(CoreAudioProperty.isVirtualDeviceName("Microsoft Teams Audio"))
        XCTAssertTrue(CoreAudioProperty.isVirtualDeviceName("ZoomAudioDevice"))
        XCTAssertFalse(CoreAudioProperty.isVirtualDeviceName("MacBook Pro Speakers"))
        XCTAssertFalse(CoreAudioProperty.isVirtualDeviceName("External Headphones"))
    }
}