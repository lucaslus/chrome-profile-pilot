import AppKit
import ApplicationServices
import ProfileCore

enum SwitchError: LocalizedError {
    case permission, duplicateName, chromeMissing, menuMissing, disabled, pressFailed, verification, creationVerification, creationFailed
    var errorDescription: String? {
        switch self {
        case .permission: return "请在系统设置 → 隐私与安全性 → 辅助功能中允许 Chrome Profile Pilot，然后重试。"
        case .duplicateName: return "有多个 Profile 使用相同名称。请先在 Chrome 中为它们设置不同名称，避免切换到错误账户。"
        case .chromeMissing: return "没有找到 Google Chrome，请先安装 Google Chrome。"
        case .menuMissing: return "无法识别 Chrome 的 Profile 菜单。请退出 Chrome 的弹出对话框后重试。"
        case .disabled: return "Chrome 暂时禁用了这个 Profile 菜单项，请先处理 Chrome 中的对话框。"
        case .pressFailed: return "Chrome 未能执行 Profile 切换，请关闭 Chrome 的菜单或对话框后重试。"
        case .verification: return "已向 Chrome 发送切换请求，但未能确认切换完成。请检查 Chrome 后重试。"
        case .creationVerification: return "已向 Chrome 发送新建请求，但尚未读取到新 Profile。请检查 Chrome 的窗口或提示，再刷新列表。"
        case .creationFailed: return "Chrome 无法创建新 Profile。请检查 Chrome 是否能正常启动，然后重试。"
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

@MainActor
final class ChromeSwitcher {
    nonisolated static let bundleID = "com.google.Chrome"
    nonisolated static var trusted: Bool { AXIsProcessTrusted() }

    nonisolated static func requestPermission() {
        let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        _ = AXIsProcessTrustedWithOptions([key: true] as CFDictionary)
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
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
