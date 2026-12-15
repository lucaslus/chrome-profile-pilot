import XCTest
@testable import ProfileHop

final class PermissionChecklistTests: XCTestCase {
    func testOpeningPanelWithEveryCombinationOfPermissions() {
        for fileDenied in [true, false] {
            for trusted in [true, false] {
                var checklist = PermissionChecklist()
                checklist.update(fileAccessDenied: fileDenied, trusted: trusted, openingPanel: true)
                XCTAssertEqual(checklist.isVisible, fileDenied || !trusted)
                XCTAssertEqual(checklist.grantedCount, (fileDenied ? 0 : 1) + (trusted ? 1 : 0))
            }
        }
    }

    func testContinuingWithoutAccessibilityOnlySkipsThisVisit() {
        var checklist = PermissionChecklist()
        checklist.update(fileAccessDenied: false, trusted: false, openingPanel: true)
        checklist.continueToProfiles()
        checklist.update(fileAccessDenied: false, trusted: false)
        XCTAssertFalse(checklist.isVisible)
        checklist.update(fileAccessDenied: false, trusted: false, openingPanel: true)
        XCTAssertTrue(checklist.isVisible)
    }

    func testRevocationAndCompletionWhilePanelIsOpen() {
        var checklist = PermissionChecklist()
        checklist.update(fileAccessDenied: false, trusted: true, openingPanel: true)
        checklist.update(fileAccessDenied: false, trusted: false)
        XCTAssertTrue(checklist.isVisible)
        checklist.update(fileAccessDenied: true, trusted: true)
        checklist.continueToProfiles()
        XCTAssertTrue(checklist.isVisible)
        checklist.update(fileAccessDenied: false, trusted: true)
        XCTAssertTrue(checklist.isComplete)
        XCTAssertTrue(checklist.isVisible)
        checklist.continueToProfiles()
        XCTAssertFalse(checklist.isVisible)
    }
}
