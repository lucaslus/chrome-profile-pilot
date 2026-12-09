import Darwin
import Foundation

public struct SemanticVersion: Comparable, Equatable, Sendable {
    public let major: Int
    public let minor: Int
    public let patch: Int
    public let prerelease: String?

    public init?(_ raw: String) {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let stripped = trimmed.hasPrefix("v") || trimmed.hasPrefix("V") ? String(trimmed.dropFirst()) : trimmed
        let withoutBuild = stripped.split(separator: "+", maxSplits: 1).first.map(String.init) ?? stripped
        let parts = withoutBuild.split(separator: "-", maxSplits: 1)
        let coreParts = parts[0].split(separator: ".")
        guard (1...3).contains(coreParts.count) else { return nil }
        let numbers = coreParts.compactMap { Int($0) }
        guard numbers.count == coreParts.count, numbers.allSatisfy({ $0 >= 0 }) else { return nil }
        self.major = numbers[0]
        self.minor = numbers.count > 1 ? numbers[1] : 0
        self.patch = numbers.count > 2 ? numbers[2] : 0
        self.prerelease = parts.count > 1 && !parts[1].isEmpty ? String(parts[1]) : nil
    }

    public var normalized: String {
        let base = "\(major).\(minor).\(patch)"
        return prerelease.map { "\(base)-\($0)" } ?? base
    }

    public static func < (lhs: SemanticVersion, rhs: SemanticVersion) -> Bool {
        if lhs.major != rhs.major { return lhs.major < rhs.major }
        if lhs.minor != rhs.minor { return lhs.minor < rhs.minor }
        if lhs.patch != rhs.patch { return lhs.patch < rhs.patch }
        switch (lhs.prerelease, rhs.prerelease) {
        case (nil, nil): return false
        case (nil, .some): return false
        case (.some, nil): return true
        case let (.some(a), .some(b)): return a.localizedStandardCompare(b) == .orderedAscending
        }
    }
}

public struct ReleaseInfo: Equatable, Sendable {
    public let currentVersion: String
    public let latestVersion: String
    public let tagName: String
    public let hasUpdate: Bool
    public let releaseURL: URL
    public let notes: String
    public let zipURL: URL?
    public let zipFileName: String?
    public let dmgURL: URL?
    public let dmgFileName: String?
    public let expectedSHA256: String?
    public let sha256SumsURL: URL?

    public var installURL: URL? { zipURL ?? dmgURL }
    public var installFileName: String? { zipURL != nil ? zipFileName : dmgFileName }

    public init(
        currentVersion: String,
        latestVersion: String,
        tagName: String,
        hasUpdate: Bool,
        releaseURL: URL,
        notes: String,
        zipURL: URL?,
        zipFileName: String?,
        dmgURL: URL?,
        dmgFileName: String?,
        expectedSHA256: String?,
        sha256SumsURL: URL?
    ) {
        self.currentVersion = currentVersion
        self.latestVersion = latestVersion
        self.tagName = tagName
        self.hasUpdate = hasUpdate
        self.releaseURL = releaseURL
        self.notes = notes
        self.zipURL = zipURL
        self.zipFileName = zipFileName
        self.dmgURL = dmgURL
        self.dmgFileName = dmgFileName
        self.expectedSHA256 = expectedSHA256
        self.sha256SumsURL = sha256SumsURL
    }
}

public enum ReleaseError: LocalizedError, Equatable {
    case invalidPayload
    case missingChecksum
    case checksumMismatch
    case invalidAsset

    public var errorDescription: String? {
        switch self {
        case .invalidPayload: return L10n.text("Couldn’t read GitHub release details.")
        case .missingChecksum: return L10n.text("This release is missing a SHA-256 checksum.")
        case .checksumMismatch: return L10n.text("The downloaded update failed SHA-256 verification.")
        case .invalidAsset: return L10n.text("The downloaded update package is invalid.")
        }
    }
}

public enum ReleaseParser {
    public static var currentArchitecture: String {
        #if arch(arm64)
        return "arm64"
        #else
        return "x86_64"
        #endif
    }

    public static func isOfficialAssetURL(_ url: URL, repo: String, tag: String, fileName: String) -> Bool {
        guard url.scheme?.lowercased() == "https",
              url.host?.lowercased() == "github.com" else { return false }
        let expectedPath = "/\(repo)/releases/download/\(tag)/\(fileName)"
        return url.path == expectedPath
    }

    public static func parseSHA256Sums(_ content: String) -> [String: String] {
        var result: [String: String] = [:]
        for line in content.split(whereSeparator: \.isNewline) {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            guard !trimmed.isEmpty, !trimmed.hasPrefix("#") else { continue }
            let parts = trimmed.split(maxSplits: 1, whereSeparator: \.isWhitespace)
            guard parts.count == 2 else { continue }
            let digest = String(parts[0]).lowercased()
            guard digest.count == 64, digest.unicodeScalars.allSatisfy({
                ("0"..."9").contains($0) || ("a"..."f").contains($0)
            }) else { continue }
            var name = String(parts[1]).trimmingCharacters(in: .whitespaces)
            if name.hasPrefix("*") { name.removeFirst() }
            let baseName = (name as NSString).lastPathComponent
            if !baseName.isEmpty {
                result[baseName] = digest
            }
        }
        return result
    }

    public static func parse(
        releaseJSON data: Data,
        sha256Sums: String? = nil,
        currentVersion: String,
        architecture: String = currentArchitecture,
        repo: String = "lucaslus/chrome-profile-pilot"
    ) throws -> ReleaseInfo {
        guard let root = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let tagName = root["tag_name"] as? String,
              let latest = SemanticVersion(tagName) else {
            throw ReleaseError.invalidPayload
        }
        let current = SemanticVersion(currentVersion)
        let hasUpdate = current.map { latest > $0 } ?? (latest.normalized != currentVersion)
        let fallbackURL = URL(string: "https://github.com/\(repo)/releases/tag/\(tagName)")!
        let releaseURL = (root["html_url"] as? String)
            .flatMap(URL.init(string:))
            .flatMap { ($0.scheme?.lowercased() == "https" && $0.host?.lowercased() == "github.com") ? $0 : nil }
            ?? fallbackURL
        let notes = (root["body"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)

        let rawAssets = root["assets"] as? [[String: Any]] ?? []
        var assetsByName: [String: URL] = [:]
        for item in rawAssets {
            guard let name = item["name"] as? String,
                  let rawURL = item["browser_download_url"] as? String,
                  let url = URL(string: rawURL),
                  isOfficialAssetURL(url, repo: repo, tag: tagName, fileName: name) else { continue }
            assetsByName[name] = url
        }

        let archSuffix = architecture == "x86_64" ? "x86_64" : "arm64"
        func pickAsset(extension ext: String) -> (String, URL)? {
            let preferredNames = [
                "ChromeProfilePilot-\(latest.normalized)-\(archSuffix).\(ext)",
                "ChromeProfilePilot-\(latest.normalized)-universal.\(ext)"
            ]
            for name in preferredNames {
                if let url = assetsByName[name] { return (name, url) }
            }
            if let match = assetsByName.first(where: { $0.key.lowercased().hasSuffix("-\(archSuffix).\(ext)") }) {
                return (match.key, match.value)
            }
            if let match = assetsByName.first(where: { $0.key.lowercased().hasSuffix("-universal.\(ext)") }) {
                return (match.key, match.value)
            }
            return nil
        }

        let pickedZip = pickAsset(extension: "zip")
        let pickedDmg = pickAsset(extension: "dmg")
        let sha256SumsURL = assetsByName.first(where: { $0.key.caseInsensitiveCompare("SHA256SUMS.txt") == .orderedSame })?.value
        let sums = sha256Sums.map(parseSHA256Sums) ?? [:]
        let targetName = pickedZip?.0 ?? pickedDmg?.0
        let expectedSHA256 = targetName.flatMap { sums[$0] }

        return ReleaseInfo(
            currentVersion: current?.normalized ?? currentVersion,
            latestVersion: latest.normalized,
            tagName: tagName,
            hasUpdate: hasUpdate,
            releaseURL: releaseURL,
            notes: notes,
            zipURL: pickedZip?.1,
            zipFileName: pickedZip?.0,
            dmgURL: pickedDmg?.1,
            dmgFileName: pickedDmg?.0,
            expectedSHA256: expectedSHA256,
            sha256SumsURL: sha256SumsURL
        )
    }
}

public enum BundleUpdater {
    public static let backupEnvKey = "PROFILEHOP_UPDATED_FROM_STAGE"
    public static let stagePrefix = ".chrome-profile-pilot-update-"

    public static func createStagingDirectory(in parent: URL) throws -> URL {
        let suffix = UUID().uuidString.replacingOccurrences(of: "-", with: "").prefix(16)
        let directory = parent.appendingPathComponent("\(stagePrefix)\(suffix)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
        return directory
    }

    public static func swapBundles(_ left: URL, _ right: URL) throws {
        let rc = left.withUnsafeFileSystemRepresentation { leftPath in
            right.withUnsafeFileSystemRepresentation { rightPath in
                guard let leftPath, let rightPath else {
                    errno = EINVAL
                    return Int32(-1)
                }
                return Darwin.renamex_np(leftPath, rightPath, UInt32(RENAME_SWAP))
            }
        }
        guard rc == 0 else {
            throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno))
        }
    }

    /// Atomically swaps the staged replacement app into `targetApp`, invokes `restart`,
    /// and rolls back automatically if launching the replacement fails.
    public static func replaceAndRestart(
        stageDirectory: URL,
        appName: String = "Chrome Profile Pilot.app",
        targetApp: URL,
        restart: () -> Error
    ) -> String {
        let stagedApp = stageDirectory.appendingPathComponent(appName, isDirectory: true)
        var isDir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: stagedApp.path, isDirectory: &isDir), isDir.boolValue else {
            try? FileManager.default.removeItem(at: stageDirectory)
            return L10n.text("Couldn’t replace the app; your current version was kept.")
        }
        do {
            try swapBundles(stagedApp, targetApp)
        } catch {
            try? FileManager.default.removeItem(at: stageDirectory)
            return L10n.text("Couldn’t replace the app; your current version was kept. %@", error.localizedDescription)
        }
        let launchError = restart()
        do {
            try swapBundles(stagedApp, targetApp)
            try? FileManager.default.removeItem(at: stageDirectory)
            return L10n.text("Couldn’t launch the updated app; your previous version was restored. %@", launchError.localizedDescription)
        } catch {
            return L10n.text("Couldn’t launch the updated app or restore the previous copy. Backup kept at %@.", stagedApp.path)
        }
    }

    public static func cleanupPreviousBundle(
        targetApp: URL,
        appName: String = "Chrome Profile Pilot.app",
        environment: [String: String] = ProcessInfo.processInfo.environment
    ) {
        guard let stageName = environment[backupEnvKey],
              stageName.hasPrefix(stagePrefix) else { return }
        let suffix = String(stageName.dropFirst(stagePrefix.count))
        guard suffix.count == 16,
              suffix.unicodeScalars.allSatisfy({
                  ("0"..."9").contains($0) || ("a"..."z").contains($0) || ("A"..."Z").contains($0)
              }) else { return }
        let stageDir = targetApp.deletingLastPathComponent().appendingPathComponent(stageName, isDirectory: true)
        guard let values = try? stageDir.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey]),
              values.isDirectory == true, values.isSymbolicLink != true else { return }
        let backupApp = stageDir.appendingPathComponent(appName, isDirectory: true)
        if FileManager.default.fileExists(atPath: backupApp.path) {
            try? FileManager.default.removeItem(at: backupApp)
        }
        try? FileManager.default.removeItem(at: stageDir)
    }
}
