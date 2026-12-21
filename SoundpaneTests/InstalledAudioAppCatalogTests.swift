import XCTest

final class InstalledAudioAppCatalogTests: XCTestCase {
    func testRejectsFinderAnd1Password() {
        XCTAssertFalse(InstalledAudioAppCatalog.isAudioCandidate(
            bundleID: "com.apple.finder",
            plist: [:],
            systemVolume: true
        ))
        XCTAssertFalse(InstalledAudioAppCatalog.isAudioCandidate(
            bundleID: "com.1password.1password",
            plist: ["LSApplicationCategoryType": "public.app-category.productivity"],
            systemVolume: false
        ))
    }

    func testAcceptsBrowsersAndSpotify() {
        XCTAssertTrue(InstalledAudioAppCatalog.isAudioCandidate(
            bundleID: "com.spotify.client",
            plist: [:],
            systemVolume: false
        ))
        XCTAssertTrue(InstalledAudioAppCatalog.isAudioCandidate(
            bundleID: "com.google.Chrome",
            plist: [:],
            systemVolume: false
        ))
    }
    func testAcceptsExactApplePhoneBundleWithoutMediaMetadata() {
        XCTAssertTrue(InstalledAudioAppCatalog.isAudioCandidate(
            bundleID: "com.apple.mobilephone", plist: [:], systemVolume: true
        ))
        XCTAssertFalse(InstalledAudioAppCatalog.isAudioCandidate(
            bundleID: "com.apple.mobilephone.helper", plist: [:], systemVolume: true
        ))
    }
}