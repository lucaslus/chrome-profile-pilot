import XCTest
@testable import ProfileCore

final class NewProfileRequestTests: XCTestCase {
    func testEveryRequestHasItsOwnSafeProfileDirectory() {
        let a = NewProfileRequest()
        let b = NewProfileRequest()
        XCTAssertNotEqual(a.directory, b.directory)
        XCTAssertTrue(ProfileCatalog.isSafeDirectory(a.directory))
        XCTAssertTrue(a.directory.hasPrefix("ProfileHop-"))
    }

    func testLoginLaunchIsScopedToNewProfileAndOfficialGooglePage() {
        let request = NewProfileRequest()
        XCTAssertEqual(request.arguments, ["--profile-directory=\(request.directory)", "--new-window", "https://accounts.google.com/ServiceLogin"])
        XCTAssertEqual(NewProfileRequest.signInURL.scheme, "https")
        XCTAssertEqual(NewProfileRequest.signInURL.host, "accounts.google.com")
    }

    func testNewDirectoryIsVisibleBeforeChromeFlushesItsCatalog() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let request = NewProfileRequest()
        let directory = root.appendingPathComponent(request.directory)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        XCTAssertEqual(ProfileCatalog.createdProfile(directory: request.directory, root: root)?.name, L10n.text("New profile"))
        let data = try JSONSerialization.data(withJSONObject: ["profile": ["name": "Person 1"]])
        try data.write(to: directory.appendingPathComponent("Preferences"))
        XCTAssertEqual(ProfileCatalog.createdProfile(directory: request.directory, root: root)?.name, "Person 1")
    }

    func testPreviewRejectsMissingOrUnrelatedDirectory() {
        XCTAssertNil(ProfileCatalog.createdProfile(directory: "../ProfileHop-bad"))
        XCTAssertNil(ProfileCatalog.createdProfile(directory: "Default"))
        XCTAssertNil(ProfileCatalog.createdProfile(directory: NewProfileRequest().directory))
    }
}
