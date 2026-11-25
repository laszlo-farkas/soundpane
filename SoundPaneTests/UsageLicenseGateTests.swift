import XCTest
@testable import SoundPane

final class UsageLicenseGateTests: XCTestCase {
    override func setUp() {
        super.setUp()
        UsageLicenseGate.resetForTesting()
    }

    override func tearDown() {
        UsageLicenseGate.resetForTesting()
        super.tearDown()
    }

    func testAcceptancePersistsCurrentVersion() {
        XCTAssertFalse(UsageLicenseGate.isAccepted)
        UsageLicenseGate.accept()
        XCTAssertTrue(UsageLicenseGate.isAccepted)
    }
}