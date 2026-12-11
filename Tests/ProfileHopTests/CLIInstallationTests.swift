import XCTest
@testable import ProfileHop

final class CLIInstallationTests: XCTestCase {
    func testOnlyAnExecutableLinkToBundledCLIIsInstalled() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let bin = root.appendingPathComponent("bin")
        try fm.createDirectory(at: bin, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: root) }
        let tool = root.appendingPathComponent("chrome-profile-pilot")
        let link = bin.appendingPathComponent(tool.lastPathComponent)
        XCTAssertTrue(fm.createFile(atPath: tool.path, contents: Data(), attributes: [.posixPermissions: 0o755]))
        XCTAssertNil(CLIInstallation.installedLink(to: tool, in: [bin]))
        try fm.copyItem(at: tool, to: link)
        XCTAssertNil(CLIInstallation.installedLink(to: tool, in: [bin]))
        try fm.removeItem(at: link)
        try fm.createSymbolicLink(at: link, withDestinationURL: tool)
        XCTAssertEqual(CLIInstallation.installedLink(to: tool, in: [bin]), link)
        try fm.removeItem(at: tool)
        XCTAssertNil(CLIInstallation.installedLink(to: tool, in: [bin]))
    }
}
