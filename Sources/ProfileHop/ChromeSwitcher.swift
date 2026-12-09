import AppKit
import ApplicationServices
import ProfileCore

enum SwitchError: LocalizedError {
    case permission, duplicateName, chromeMissing, menuMissing, disabled, pressFailed, verification, creationVerification, creationFailed
    var errorDescription: String? {
        switch self {
        case .permission: return L10n.text("Enable Accessibility to switch windows.")
        case .duplicateName: return L10n.text("Rename profiles with duplicate names in Chrome.")
        case .chromeMissing: return L10n.text("Install Google Chrome to continue.")
        case .menuMissing: return L10n.text("Profile menu unavailable. Close any Chrome dialogs and retry.")
        case .disabled: return L10n.text("Close any Chrome dialogs and try again.")
        case .pressFailed: return L10n.text("Couldn’t switch profiles. Close any Chrome menus and retry.")
        case .verification: return L10n.text("Couldn’t confirm the switch. Check Chrome.")
        case .creationVerification: return L10n.text("Profile not yet listed. Check Chrome and refresh.")
        case .creationFailed: return L10n.text("Couldn’t create a profile. Reopen Chrome and retry.")
        }
    }
}

enum ChromeAX {
    static func attribute(_ element: AXUIElement, _ key: String) -> CFTypeRef? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, key as CFString, &value) == .success else { return nil }
        return value
    }
    static func children(_ element: AXUIElement) -> [AXUIElement] {
        attribute(element, kAXChildrenAttribute) as? [AXUIElement] ?? []
    }
    static func title(_ element: AXUIElement) -> String {
        attribute(element, kAXTitleAttribute) as? String ?? ""
    }
    static func menuItems(_ app: AXUIElement, names: Set<String>) -> [AXUIElement] {
        guard let bar = attribute(app, kAXMenuBarAttribute), CFGetTypeID(bar) == AXUIElementGetTypeID() else { return [] }
        let menuBar = bar as! AXUIElement
        let knownTitles: Set<String> = ["Profiles", "People", "个人资料", "個人資料", "用户", "使用者", "人物", "プロフィール", "프로필", "Profile", "Profils", "Perfiles", "Perfis"]
        var best: (score: Int, items: [AXUIElement]) = (0, [])
        for top in children(menuBar) {
            let items = children(top).flatMap { children($0) }
            let matches = items.filter { names.contains(title($0)) }
            if knownTitles.contains(title(top)), !matches.isEmpty { return items }
            if matches.count > best.score { best = (matches.count, items) }
        }
        // A single coincidental bookmark title must not be treated as a profile.
        return best.score >= max(2, names.count / 2) ? best.items : []
    }
    static func marked(_ element: AXUIElement) -> Bool {
        !(attribute(element, kAXMenuItemMarkCharAttribute) as? String ?? "").isEmpty
    }
}

enum PrivacySettings {
    static let accessibilityURL = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!
    static let filesAndFoldersURL = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_FilesAndFolders")!

    static var usesModernDeviceControlLabel: Bool {
        ProcessInfo.processInfo.operatingSystemVersion.majorVersion >= 27
    }

    static var accessibilityTitle: String {
        usesModernDeviceControlLabel ? L10n.text("Device Control and Data Access") : L10n.text("Accessibility")
    }

    static func accessibilitySettingsLabel(showShortcut: Bool = false) -> String {
        if usesModernDeviceControlLabel {
            return showShortcut ? L10n.text("Open Device Control and Data Access settings (⌘O)")
                                : L10n.text("Open Device Control and Data Access settings")
        }
        return showShortcut ? L10n.text("Open Accessibility settings (⌘O)")
                            : L10n.text("Open Accessibility settings")
    }

    static func open(_ url: URL) {
        NSWorkspace.shared.open(url)
    }

    static func isTranslocated(bundlePath: String = Bundle.main.bundlePath) -> Bool {
        bundlePath.contains("/AppTranslocation/")
    }
}

@MainActor
final class ChromeSwitcher {
    nonisolated static let bundleID = "com.google.Chrome"
    nonisolated static var trusted: Bool { AXIsProcessTrusted() }

    nonisolated static func requestPermission() {
        let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        _ = AXIsProcessTrustedWithOptions([key: true] as CFDictionary)
        PrivacySettings.open(PrivacySettings.accessibilityURL)
    }

    func openProfilePicker() async throws {
        let workspace = NSWorkspace.shared
        guard let chrome = workspace.urlForApplication(withBundleIdentifier: Self.bundleID) else {
            throw SwitchError.chromeMissing
        }
        let picker = URL(string: "chrome://profile-picker/")!
        let config = NSWorkspace.OpenConfiguration()
        config.activates = true
        _ = try await workspace.open([picker], withApplicationAt: chrome, configuration: config)
    }

    func addProfile() async throws -> ChromeProfile {
        guard let chromeURL = NSWorkspace.shared.urlForApplication(withBundleIdentifier: Self.bundleID) else {
            throw SwitchError.chromeMissing
        }
        var request = NewProfileRequest()
        // Even though UUID collisions are extremely unlikely, never target an
        // existing directory when the action promises a separate account.
        while FileManager.default.fileExists(atPath: ProfileCatalog.chromeRoot.appendingPathComponent(request.directory).path) {
            request = NewProfileRequest()
        }
        guard let executable = Bundle(url: chromeURL)?.executableURL else { throw SwitchError.chromeMissing }
        // Chrome's executable forwards these scoped arguments through its
        // singleton when the browser is already running.
        let process = Process()
        process.executableURL = executable
        process.arguments = request.arguments
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try process.run()
        // Process creation alone doesn't prove Chrome created the profile.
        for _ in 0..<80 {
            if let profiles = try? ProfileCatalog.load(), let created = profiles.first(where: { $0.id == request.directory }) {
                return created
            }
            if let created = ProfileCatalog.createdProfile(directory: request.directory) { return created }
            if !process.isRunning && process.terminationStatus != 0 { throw SwitchError.creationFailed }
            try await Task.sleep(nanoseconds: 100_000_000)
        }
        throw SwitchError.creationVerification
    }

    func switchTo(_ profile: ChromeProfile, profiles: [ChromeProfile]) async throws {
        guard ProfileCatalog.uniqueMenuName(for: profile, in: profiles) else { throw SwitchError.duplicateName }
        guard let chromeURL = NSWorkspace.shared.urlForApplication(withBundleIdentifier: Self.bundleID) else {
            throw SwitchError.chromeMissing
        }
        guard let chrome = NSRunningApplication.runningApplications(withBundleIdentifier: Self.bundleID).first else {
            let config = NSWorkspace.OpenConfiguration()
            config.arguments = ["--profile-directory=\(profile.directory)"]
            config.activates = true
            _ = try await NSWorkspace.shared.openApplication(at: chromeURL, configuration: config)
            return
        }
        guard Self.trusted else { throw SwitchError.permission }
        chrome.activate(options: [.activateIgnoringOtherApps])
        let app = AXUIElementCreateApplication(chrome.processIdentifier)
        AXUIElementSetMessagingTimeout(app, 0.5)
        let names = Set(profiles.map(\.menuName))
        var target: AXUIElement?
        for _ in 0..<12 {
            let items = ChromeAX.menuItems(app, names: names).filter { ChromeAX.title($0) == profile.menuName }
            if items.count > 1 { throw SwitchError.duplicateName }
            if let first = items.first { target = first; break }
            try await Task.sleep(nanoseconds: 100_000_000)
        }
        guard let target else { throw SwitchError.menuMissing }
        guard ChromeAX.attribute(target, kAXEnabledAttribute) as? Bool != false else { throw SwitchError.disabled }
        // Let Chrome's own menu action focus the existing window, or create one
        // only when this profile has no window. Do not use --new-window here.
        guard AXUIElementPerformAction(target, kAXPressAction as CFString) == .success else {
            throw SwitchError.pressFailed
        }
        for _ in 0..<40 {
            let items = ChromeAX.menuItems(app, names: names)
            if let item = items.first(where: { ChromeAX.title($0) == profile.menuName }), ChromeAX.marked(item) { return }
            try await Task.sleep(nanoseconds: 100_000_000)
        }
        throw SwitchError.verification
    }
}
