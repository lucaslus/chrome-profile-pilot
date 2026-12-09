import Darwin
import Foundation

public struct ChromeProfile: Identifiable, Equatable, Sendable {
    public var id: String { directory }
    public let directory: String
    public let name: String
    public let avatarFileName: String?
    public let menuName: String

    public init(directory: String, name: String, avatarFileName: String? = nil, menuName: String? = nil) {
        self.directory = directory
        self.name = name
        self.avatarFileName = avatarFileName
        self.menuName = menuName ?? name
    }

    public func matches(_ query: String) -> Bool {
        let tokens = query.split(whereSeparator: \.isWhitespace)
        return tokens.allSatisfy { token in
            name.range(of: token, options: [.caseInsensitive, .diacriticInsensitive]) != nil ||
            menuName.range(of: token, options: [.caseInsensitive, .diacriticInsensitive]) != nil ||
            directory.range(of: token, options: [.caseInsensitive, .diacriticInsensitive]) != nil
        }
    }
}

public enum ProfileError: LocalizedError, Equatable {
    case invalidState, missingProfiles, permissionDenied
    public var errorDescription: String? {
        switch self {
        case .invalidState: return L10n.text("Cannot read Chrome’s profile settings. Reopen Chrome.")
        case .missingProfiles: return L10n.text("Create a profile in Chrome to get started.")
        case .permissionDenied: return L10n.text("Allow Chrome data access in Privacy & Security → Files & Folders (or Full Disk Access).")
        }
    }

    public static func isPermissionDenied(_ error: Error) -> Bool {
        var current: NSError? = error as NSError
        while let nsError = current {
            if nsError.domain == NSCocoaErrorDomain, nsError.code == CocoaError.fileReadNoPermission.rawValue {
                return true
            }
            if nsError.domain == NSPOSIXErrorDomain,
               nsError.code == Int(EPERM) || nsError.code == Int(EACCES) {
                return true
            }
            current = nsError.userInfo[NSUnderlyingErrorKey] as? NSError
        }
        return false
    }
}

public enum ProfileCatalog {
    public static var chromeRoot: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/Google/Chrome", isDirectory: true)
    }

    public static func isSafeDirectory(_ value: String) -> Bool {
        !value.isEmpty && value != "." && value != ".." &&
        !value.contains("/") && !value.contains("\\") && !value.contains("\0") &&
        value != "Guest Profile" && value != "System Profile"
    }

    public static func isSafeAvatarFile(_ value: String) -> Bool {
        isSafeDirectory(value) && ["png", "jpg", "jpeg", "webp", "heic"].contains((value as NSString).pathExtension.lowercased())
    }

    public static func avatarURL(for profile: ChromeProfile, root: URL = chromeRoot) -> URL? {
        guard isSafeDirectory(profile.directory) else { return nil }
        let fileName = profile.avatarFileName ?? "Google Profile Picture.png"
        guard isSafeAvatarFile(fileName) else { return nil }
        let directory = root.appendingPathComponent(profile.directory, isDirectory: true).resolvingSymlinksInPath()
        let candidate = directory.appendingPathComponent(fileName).resolvingSymlinksInPath()
        guard candidate.deletingLastPathComponent().path == directory.path,
              FileManager.default.fileExists(atPath: candidate.path) else { return nil }
        return candidate
    }

    public static func decode(_ data: Data, savedOrder: [String] = []) throws -> [ChromeProfile] {
        guard let root = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let profile = root["profile"] as? [String: Any],
              let cache = profile["info_cache"] as? [String: [String: Any]] else {
            throw ProfileError.invalidState
        }
        let profiles = cache.compactMap { key, value -> ChromeProfile? in
            guard isSafeDirectory(key), value["is_omitted_from_profile_list"] as? Bool != true,
                  let name = value["name"] as? String, !name.trimmingCharacters(in: .whitespaces).isEmpty else { return nil }
            let avatar = value["gaia_picture_file_name"] as? String
            return ChromeProfile(directory: key, name: name, avatarFileName: avatar.flatMap { isSafeAvatarFile($0) ? $0 : nil },
                                 menuName: menuDisplayName(value, all: cache.filter { $0.key != key }.map(\.value)))
        }
        let chromeOrder = profile["profiles_order"] as? [String] ?? []
        return order(profiles, preferred: savedOrder + chromeOrder)
    }

    // Match Chromium's ProfileAttributesEntry::GetName/ShouldShowProfileLocalName.
    private static func menuDisplayName(_ value: [String: Any], all: [[String: Any]]) -> String {
        func gaiaName(_ info: [String: Any]) -> String {
            let given = info["gaia_given_name"] as? String ?? ""
            return given.isEmpty ? (info["gaia_name"] as? String ?? "") : given
        }
        func asciiLower(_ value: String) -> String {
            String(decoding: value.utf8.map { (65...90).contains($0) ? $0 + 32 : $0 }, as: UTF8.self)
        }
        let local = value["name"] as? String ?? ""
        let gaia = gaiaName(value)
        guard !gaia.isEmpty else { return local }
        guard asciiLower(gaia) != asciiLower(local) else { return gaia }
        let customized = value["is_using_default_name"] as? Bool != true
        let needsDisambiguation = all.contains { other in
            gaiaName(other) == gaia &&
            (asciiLower(other["name"] as? String ?? "") == asciiLower(gaia) || other["is_using_default_name"] as? Bool == true)
        }
        return customized || needsDisambiguation ? "\(gaia) (\(local))" : gaia
    }

    public static func order(_ profiles: [ChromeProfile], preferred: [String]) -> [ChromeProfile] {
        var seen = Set<String>()
        let unique = profiles.filter { seen.insert($0.id).inserted }
        let lookup = Dictionary(uniqueKeysWithValues: unique.map { ($0.id, $0) })
        seen.removeAll()
        var result = preferred.compactMap { id -> ChromeProfile? in
            guard let profile = lookup[id], seen.insert(id).inserted else { return nil }
            return profile
        }
        result += unique.filter { !seen.contains($0.id) }.sorted {
            $0.directory.localizedStandardCompare($1.directory) == .orderedAscending
        }
        return result
    }

    public static func hasReadAccess(root: URL = chromeRoot) -> Bool {
        let url = root.appendingPathComponent("Local State")
        let fd = Darwin.open(url.path, O_RDONLY)
        if fd >= 0 {
            Darwin.close(fd)
            return true
        }
        return errno != EPERM && errno != EACCES
    }

    public static func load(savedOrder: [String] = [], root: URL = chromeRoot) throws -> [ChromeProfile] {
        let url = root.appendingPathComponent("Local State")
        let data: Data
        do {
            data = try Data(contentsOf: url)
        } catch {
            if ProfileError.isPermissionDenied(error) { throw ProfileError.permissionDenied }
            throw error
        }
        let result = try decode(data, savedOrder: savedOrder)
        guard !result.isEmpty else { throw ProfileError.missingProfiles }
        return result
    }

    /// Chrome may flush Local State later than the profile directory. Preview
    /// only a directory created by this app, until Chrome persists its catalog.
    public static func createdProfile(directory: String, root: URL = chromeRoot) -> ChromeProfile? {
        guard isSafeDirectory(directory), directory.hasPrefix("ProfileHop-") else { return nil }
        let url = root.appendingPathComponent(directory, isDirectory: true)
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory), isDirectory.boolValue else { return nil }
        var name = L10n.text("New profile")
        if let data = try? Data(contentsOf: url.appendingPathComponent("Preferences")),
           let preferences = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let profile = preferences["profile"] as? [String: Any],
           let savedName = profile["name"] as? String, !savedName.isEmpty { name = savedName }
        return ChromeProfile(directory: directory, name: name)
    }

    // A menu title is not a stable ID. Refuse ambiguous names rather than selecting
    // an arbitrary account when two profiles share the same display name.
    public static func uniqueMenuName(for profile: ChromeProfile, in profiles: [ChromeProfile]) -> Bool {
        profiles.filter { $0.menuName == profile.menuName }.count == 1
    }
}
