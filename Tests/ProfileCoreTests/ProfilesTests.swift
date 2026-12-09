import XCTest
@testable import ProfileCore

final class ProfilesTests: XCTestCase {
    func fixture(_ cache: [String: [String: Any]], order: [String] = []) throws -> Data {
        try JSONSerialization.data(withJSONObject: ["profile": ["info_cache": cache, "profiles_order": order]])
    }

    func testSavedSlotsStayStableAndNewProfilesAppend() throws {
        let data = try fixture(["Default": ["name": "Personal"], "Profile 1": ["name": "Work"],
                               "Profile 2": ["name": "New"]], order: ["Profile 2", "Default", "Profile 1"])
        let result = try ProfileCatalog.decode(data, savedOrder: ["Profile 1", "gone", "Profile 1", "Default"])
        XCTAssertEqual(result.map(\.id), ["Profile 1", "Default", "Profile 2"])
    }

    func testExcludesHiddenSystemAndUnsafePaths() throws {
        let data = try fixture(["Default": ["name": "Personal"], "../bad": ["name": "Bad"],
                               "Guest Profile": ["name": "Guest"], "System Profile": ["name": "System"],
                               "Profile 2": ["name": "Hidden", "is_omitted_from_profile_list": true],
                               "Profile 3": ["name": " "]])
        XCTAssertEqual(try ProfileCatalog.decode(data).map(\.id), ["Default"])
    }

    func testMalformedInputDoesNotProduceAnAccount() throws {
        XCTAssertThrowsError(try ProfileCatalog.decode(Data("{}".utf8)))
        XCTAssertThrowsError(try ProfileCatalog.decode(Data("{broken".utf8)))
    }

    func testSearchMatchesAllTokensAndAccents() {
        let profile = ChromeProfile(directory: "Profile 10", name: "Café Work")
        XCTAssertTrue(profile.matches("CAFE 10"))
        XCTAssertFalse(profile.matches("work 2"))
        XCTAssertTrue(profile.matches("  "))
    }

    func testAvatarMetadataCannotEscapeProfileDirectory() throws {
        let data = try fixture(["Default": ["name": "Work", "gaia_picture_file_name": "../../private.png"],
                               "Profile 1": ["name": "Personal", "gaia_picture_file_name": "Google Profile Picture.png"]])
        let profiles = try ProfileCatalog.decode(data)
        XCTAssertNil(profiles.first(where: { $0.id == "Default" })?.avatarFileName)
        XCTAssertEqual(profiles.first(where: { $0.id == "Profile 1" })?.avatarFileName, "Google Profile Picture.png")
        XCTAssertFalse(ProfileCatalog.isSafeAvatarFile("/tmp/avatar.png"))
        XCTAssertFalse(ProfileCatalog.isSafeAvatarFile("Local State"))
    }

    func testDuplicateDisplayNamesCannotBeSwitchedByMenu() {
        let a = ChromeProfile(directory: "Default", name: "Work")
        let b = ChromeProfile(directory: "Profile 1", name: "Work")
        XCTAssertFalse(ProfileCatalog.uniqueMenuName(for: a, in: [a, b]))
        XCTAssertTrue(ProfileCatalog.uniqueMenuName(for: a, in: [a]))
    }

    func testChromeQualifiedAccountMenuNames() throws {
        let data = try fixture(["Default": ["name": "Work", "gaia_given_name": "Alex", "is_using_default_name": false],
                               "Profile 1": ["name": "ALEX", "gaia_given_name": "Alex", "is_using_default_name": false]])
        let profiles = try ProfileCatalog.decode(data)
        XCTAssertEqual(profiles.first(where: { $0.id == "Default" })?.menuName, "Alex (Work)")
        XCTAssertEqual(profiles.first(where: { $0.id == "Profile 1" })?.menuName, "Alex")
        XCTAssertTrue(profiles[0].matches("Alex"))
    }

    func testChromeDisambiguatesAccountsWithDefaultProfileNames() throws {
        let data = try fixture(["Default": ["name": "Person 1", "gaia_given_name": "Alex", "is_using_default_name": true],
                               "Profile 1": ["name": "Person 2", "gaia_given_name": "Alex", "is_using_default_name": true]])
        let profiles = try ProfileCatalog.decode(data)
        XCTAssertEqual(Set(profiles.map(\.menuName)), ["Alex (Person 1)", "Alex (Person 2)"])
    }

    func testPermissionDeniedErrorDetection() {
        XCTAssertTrue(ProfileError.isPermissionDenied(CocoaError(.fileReadNoPermission)))
        XCTAssertTrue(ProfileError.isPermissionDenied(POSIXError(.EPERM)))
        XCTAssertTrue(ProfileError.isPermissionDenied(POSIXError(.EACCES)))
        let wrapped = NSError(domain: NSCocoaErrorDomain, code: CocoaError.fileReadUnknown.rawValue,
                              userInfo: [NSUnderlyingErrorKey: NSError(domain: NSPOSIXErrorDomain, code: Int(EPERM))])
        XCTAssertTrue(ProfileError.isPermissionDenied(wrapped))
        XCTAssertFalse(ProfileError.isPermissionDenied(CocoaError(.fileReadNoSuchFile)))
        XCTAssertFalse(ProfileError.isPermissionDenied(POSIXError(.ENOENT)))
    }

    func testLoadMapsUnreadableLocalStateToPermissionDenied() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("ProfileCatalogTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let localState = directory.appendingPathComponent("Local State")
        defer {
            try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: localState.path)
            try? FileManager.default.removeItem(at: directory)
        }
        try fixture(["Default": ["name": "Work"]]).write(to: localState)
        XCTAssertTrue(ProfileCatalog.hasReadAccess(root: directory))
        XCTAssertEqual(try ProfileCatalog.load(root: directory).map(\.name), ["Work"])

        try FileManager.default.setAttributes([.posixPermissions: 0o000], ofItemAtPath: localState.path)
        XCTAssertFalse(ProfileCatalog.hasReadAccess(root: directory))
        XCTAssertThrowsError(try ProfileCatalog.load(root: directory)) { error in
            XCTAssertEqual(error as? ProfileError, .permissionDenied)
        }

        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: localState.path)
        XCTAssertTrue(ProfileCatalog.hasReadAccess(root: directory))
        try FileManager.default.removeItem(at: localState)
        XCTAssertTrue(ProfileCatalog.hasReadAccess(root: directory))
    }
}
