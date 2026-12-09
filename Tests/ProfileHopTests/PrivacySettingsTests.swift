import XCTest
@testable import ProfileHop

final class PrivacySettingsTests: XCTestCase {
    func testDetectsAppTranslocationPaths() {
        XCTAssertTrue(PrivacySettings.isTranslocated(
            bundlePath: "/private/var/folders/29/abc/T/AppTranslocation/941B84D5/d/Chrome Profile Pilot.app"))
        XCTAssertFalse(PrivacySettings.isTranslocated(bundlePath: "/Applications/Chrome Profile Pilot.app"))
    }

    func testPrivacySettingsURLsUseExpectedAnchors() {
        XCTAssertEqual(PrivacySettings.accessibilityURL.absoluteString,
                       "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")
        XCTAssertEqual(PrivacySettings.filesAndFoldersURL.absoluteString,
                       "x-apple.systempreferences:com.apple.preference.security?Privacy_FilesAndFolders")
    }
}
