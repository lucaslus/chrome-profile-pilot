import Foundation
import XCTest
@testable import ProfileCore

final class ReleaseUpdateTests: XCTestCase {
    func testSemanticVersionComparison() throws {
        let v141 = try XCTUnwrap(SemanticVersion("1.4.1"))
        let v150rc = try XCTUnwrap(SemanticVersion("v1.5.0-rc.1"))
        let v150 = try XCTUnwrap(SemanticVersion("v1.5.0"))
        let v200 = try XCTUnwrap(SemanticVersion("2.0"))
        XCTAssertTrue(v141 < v150rc)
        XCTAssertTrue(v150rc < v150)
        XCTAssertTrue(v150 < v200)
        XCTAssertEqual(v150.normalized, "1.5.0")
        XCTAssertNil(SemanticVersion(""))
        XCTAssertNil(SemanticVersion("not-a-version"))
    }

    func testParsesOfficialGitHubReleaseAssetsAndSHA256() throws {
        let armZip = "ChromeProfilePilot-1.5.0-arm64.zip"
        let armDmg = "ChromeProfilePilot-1.5.0-arm64.dmg"
        let x64Zip = "ChromeProfilePilot-1.5.0-x86_64.zip"
        let armDigest = String(repeating: "a", count: 64)
        let x64Digest = String(repeating: "b", count: 64)
        let payload: [String: Any] = [
            "tag_name": "v1.5.0",
            "html_url": "https://github.com/lucaslus/chrome-profile-pilot/releases/tag/v1.5.0",
            "body": "macOS 27 permissions and DMG installer",
            "assets": [
                [
                    "name": armZip,
                    "browser_download_url": "https://github.com/lucaslus/chrome-profile-pilot/releases/download/v1.5.0/\(armZip)"
                ],
                [
                    "name": armDmg,
                    "browser_download_url": "https://github.com/lucaslus/chrome-profile-pilot/releases/download/v1.5.0/\(armDmg)"
                ],
                [
                    "name": x64Zip,
                    "browser_download_url": "https://github.com/lucaslus/chrome-profile-pilot/releases/download/v1.5.0/\(x64Zip)"
                ],
                [
                    "name": "SHA256SUMS.txt",
                    "browser_download_url": "https://github.com/lucaslus/chrome-profile-pilot/releases/download/v1.5.0/SHA256SUMS.txt"
                ],
                // Spoofed external download host must be ignored.
                [
                    "name": "ChromeProfilePilot-1.5.0-universal.zip",
                    "browser_download_url": "https://evil.example.com/ChromeProfilePilot-1.5.0-universal.zip"
                ]
            ]
        ]
        let json = try JSONSerialization.data(withJSONObject: payload)
        let sums = """
        \(armDigest)  \(armZip)
        \(x64Digest) *\(x64Zip)
        not-a-digest  broken.zip
        """

        let armRelease = try ReleaseParser.parse(releaseJSON: json, sha256Sums: sums, currentVersion: "1.4.1", architecture: "arm64")
        XCTAssertTrue(armRelease.hasUpdate)
        XCTAssertEqual(armRelease.latestVersion, "1.5.0")
        XCTAssertEqual(armRelease.zipFileName, armZip)
        XCTAssertEqual(armRelease.dmgFileName, armDmg)
        XCTAssertEqual(armRelease.expectedSHA256, armDigest)
        XCTAssertNotNil(armRelease.sha256SumsURL)

        let x64Release = try ReleaseParser.parse(releaseJSON: json, sha256Sums: sums, currentVersion: "1.5.0", architecture: "x86_64")
        XCTAssertFalse(x64Release.hasUpdate)
        XCTAssertEqual(x64Release.zipFileName, x64Zip)
        XCTAssertEqual(x64Release.expectedSHA256, x64Digest)
        XCTAssertNil(x64Release.dmgURL)
    }

    func testFailedRestartAtomicallyRollsBackTargetBundle() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("BundleUpdaterTest-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }

        let target = root.appendingPathComponent("Chrome Profile Pilot.app", isDirectory: true)
        let stage = try BundleUpdater.createStagingDirectory(in: root)
        let staged = stage.appendingPathComponent("Chrome Profile Pilot.app", isDirectory: true)
        for (bundle, marker) in [(target, "old"), (staged, "new")] {
            try FileManager.default.createDirectory(at: bundle, withIntermediateDirectories: true)
            try Data(marker.utf8).write(to: bundle.appendingPathComponent("version"))
        }

        let message = BundleUpdater.replaceAndRestart(stageDirectory: stage, targetApp: target) {
            // Inside restart, the new bundle must already be live at `target`.
            let live = try? String(contentsOf: target.appendingPathComponent("version"), encoding: .utf8)
            XCTAssertEqual(live, "new")
            return NSError(domain: NSPOSIXErrorDomain, code: Int(ENOEXEC))
        }
        XCTAssertFalse(message.isEmpty)
        XCTAssertEqual(try String(contentsOf: target.appendingPathComponent("version"), encoding: .utf8), "old")
        XCTAssertFalse(FileManager.default.fileExists(atPath: stage.path))
    }

    func testIncompleteStageDoesNotModifyInstalledBundle() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("BundleUpdaterEmpty-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }

        let target = root.appendingPathComponent("Chrome Profile Pilot.app", isDirectory: true)
        try FileManager.default.createDirectory(at: target, withIntermediateDirectories: true)
        try Data("old".utf8).write(to: target.appendingPathComponent("version"))
        let stage = try BundleUpdater.createStagingDirectory(in: root)

        let message = BundleUpdater.replaceAndRestart(stageDirectory: stage, targetApp: target) {
            XCTFail("restart must not run when staged app is missing")
            return NSError(domain: NSPOSIXErrorDomain, code: Int(EINVAL))
        }
        XCTAssertFalse(message.isEmpty)
        XCTAssertEqual(try String(contentsOf: target.appendingPathComponent("version"), encoding: .utf8), "old")
    }

    func testCleanupRemovesOnlyValidStageDirectory() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("BundleCleanup-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }

        let target = root.appendingPathComponent("Chrome Profile Pilot.app", isDirectory: true)
        try FileManager.default.createDirectory(at: target, withIntermediateDirectories: true)

        let stage = try BundleUpdater.createStagingDirectory(in: root)
        let backup = stage.appendingPathComponent("Chrome Profile Pilot.app", isDirectory: true)
        try FileManager.default.createDirectory(at: backup, withIntermediateDirectories: true)

        // Path traversal env value must be ignored.
        BundleUpdater.cleanupPreviousBundle(targetApp: target, environment: [BundleUpdater.backupEnvKey: "../escape"])
        XCTAssertTrue(FileManager.default.fileExists(atPath: stage.path))

        // Valid stage directory name is cleaned up completely.
        BundleUpdater.cleanupPreviousBundle(targetApp: target, environment: [BundleUpdater.backupEnvKey: stage.lastPathComponent])
        XCTAssertFalse(FileManager.default.fileExists(atPath: stage.path))
    }
}
