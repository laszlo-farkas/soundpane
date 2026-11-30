import XCTest

final class VersionCompareTests: XCTestCase {
    func testNewerPatchAndEqual() {
        XCTAssertTrue(VersionCompare.isNewer("1.0.1", than: "1.0.0"))
        XCTAssertFalse(VersionCompare.isNewer("1.0.0", than: "1.0.0"))
        XCTAssertFalse(VersionCompare.isNewer("1.0.0", than: "1.0.1"))
    }

    func testNewerMinorAndMajor() {
        XCTAssertTrue(VersionCompare.isNewer("1.1.0", than: "1.0.9"))
        XCTAssertTrue(VersionCompare.isNewer("2.0.0", than: "1.9.9"))
    }
}