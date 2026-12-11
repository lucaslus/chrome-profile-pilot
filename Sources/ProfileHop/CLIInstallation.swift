import Foundation
import ProfileCore

enum CLIInstallation {
    static let app = URL(fileURLWithPath: "/Applications/Chrome Profile Pilot.app")
    static let tool = app.appendingPathComponent("Contents/Resources/chrome-profile-pilot")

    static var installedLink: URL? {
        let user = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".local/bin")
        return installedLink(to: tool, in: [user, URL(fileURLWithPath: "/usr/local/bin")])
    }

    static func installedLink(to tool: URL, in directories: [URL]) -> URL? {
        guard FileManager.default.isExecutableFile(atPath: tool.path) else { return nil }
        return directories.map { $0.appendingPathComponent(tool.lastPathComponent) }.first {
            FileManager.default.isExecutableFile(atPath: $0.path) &&
                $0.resolvingSymlinksInPath().path == tool.resolvingSymlinksInPath().path
        }
    }

    enum Outcome {
        case installed, cancelled, failed(String)
    }

    static func install() -> Outcome {
        guard Bundle.main.bundleURL.standardizedFileURL.path == app.path else {
            return .failed(L10n.text("Open Chrome Profile Pilot from Applications and try again."))
        }
        guard let installer = Bundle.main.url(forResource: "install-cli", withExtension: nil) else {
            return .failed(L10n.text("Reinstall Chrome Profile Pilot and try again."))
        }
        let process = Process()
        process.executableURL = installer
        process.arguments = ["--gui"]
        process.standardInput = FileHandle.nullDevice
        do {
            try process.run()
            process.waitUntilExit()
        } catch {
            return .failed(error.localizedDescription)
        }
        switch process.terminationStatus {
        case 0 where installedLink != nil: return .installed
        case 2: return .failed(L10n.text("Another file already exists at %@.", "/usr/local/bin/chrome-profile-pilot"))
        case 3: return .cancelled
        default: return .failed(L10n.text("Check write access to /usr/local/bin and try again."))
        }
    }
}
