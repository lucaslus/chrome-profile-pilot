import AppKit
import ApplicationServices
import ProfileCore

enum AgentCommand: Equatable {
    case list, active, activate(String)

    init(_ arguments: [String]) throws {
        if arguments == ["list"] { self = .list }
        else if arguments == ["active"] { self = .active }
        else if arguments.count == 2, arguments[0] == "activate", ProfileCatalog.isSafeDirectory(arguments[1]) {
            self = .activate(arguments[1])
        } else {
            throw AgentFailure("usage", "Use list, active, or activate <directory>.")
        }
    }
}

struct AgentFailure: Error {
    let code: String
    let message: String

    init(_ code: String, _ message: String) {
        self.code = code
        self.message = message
    }

    init(_ error: Error) {
        switch error {
        case let failure as AgentFailure: self = failure
        case SwitchError.permission: self.init("accessibility_required", error.localizedDescription)
        case ProfileError.permissionDenied: self.init("profile_access_denied", error.localizedDescription)
        case SwitchError.chromeMissing: self.init("chrome_missing", error.localizedDescription)
        case SwitchError.duplicateName: self.init("ambiguous_profile", error.localizedDescription)
        case SwitchError.verification: self.init("activation_unconfirmed", error.localizedDescription)
        case is SwitchError: self.init("switch_failed", error.localizedDescription)
        default: self.init("operation_failed", error.localizedDescription)
        }
    }
}

@MainActor
enum AgentCLI {
    struct Focus {
        let profile: ChromeProfile
        let pid: pid_t
        let frontmost: Bool

        var response: [String: Any] {
            ["ok": true, "directory": profile.id, "name": profile.name,
             "chromePID": Int(pid), "frontmost": frontmost]
        }
    }

    // Read Chrome's own checked profile while its focused window stays the same.
    static func focus(in profiles: [ChromeProfile], requireRunning: Bool = false) throws -> Focus? {
        guard ChromeSwitcher.trusted else { throw SwitchError.permission }
        let processes = NSRunningApplication.runningApplications(withBundleIdentifier: ChromeSwitcher.bundleID)
            .filter { !$0.isTerminated }
        if processes.isEmpty {
            if requireRunning { throw AgentFailure("chrome_not_running", "Chrome is not running.") }
            return nil
        }
        guard processes.count == 1, let chrome = processes.first else {
            throw AgentFailure("ambiguous_chrome", "Multiple Chrome processes own browser windows.")
        }
        let app = AXUIElementCreateApplication(chrome.processIdentifier)
        AXUIElementSetMessagingTimeout(app, 0.5)
        guard let raw = ChromeAX.attribute(app, kAXFocusedWindowAttribute),
              CFGetTypeID(raw) == AXUIElementGetTypeID() else { return nil }
        let window = raw as! AXUIElement
        guard ChromeAX.attribute(window, kAXSubroleAttribute) as? String == kAXStandardWindowSubrole,
              ChromeAX.attribute(window, kAXMinimizedAttribute) as? Bool != true,
              ChromeAX.attribute(window, kAXModalAttribute) as? Bool != true else { return nil }
        let names = Set(profiles.map(\.menuName))
        let marked = ChromeAX.menuItems(app, names: names).filter {
            names.contains(ChromeAX.title($0)) && ChromeAX.marked($0)
        }
        guard marked.count == 1 else { return nil }
        let title = ChromeAX.title(marked[0])
        let matches = profiles.filter { $0.menuName == title }
        guard matches.count == 1 else { throw SwitchError.duplicateName }
        guard let current = ChromeAX.attribute(app, kAXFocusedWindowAttribute), CFEqual(current, window) else { return nil }
        return Focus(profile: matches[0], pid: chrome.processIdentifier,
                     frontmost: NSWorkspace.shared.frontmostApplication?.processIdentifier == chrome.processIdentifier)
    }

    static func execute(_ command: AgentCommand) async throws -> [String: Any] {
        let order = UserDefaults.standard.stringArray(forKey: "profileOrder") ?? []
        let profiles = try ProfileCatalog.load(savedOrder: order)
        switch command {
        case .list:
            return ["ok": true, "profiles": profiles.map { ["directory": $0.id, "name": $0.name] }]
        case .active:
            guard let current = try focus(in: profiles, requireRunning: true) else {
                throw AgentFailure("no_focused_profile", "Chrome has no identifiable focused profile window.")
            }
            return current.response
        case .activate(let directory):
            guard let target = profiles.first(where: { $0.id == directory }) else {
                throw AgentFailure("profile_not_found", "Unknown profile directory. Use list to find its ID.")
            }
            if let current = try focus(in: profiles), current.frontmost, current.profile.id == directory {
                return current.response
            }
            try await ChromeSwitcher().switchTo(target, profiles: profiles)
            for _ in 0..<60 {
                if let current = try focus(in: profiles), current.frontmost, current.profile.id == directory {
                    return current.response
                }
                try await Task.sleep(nanoseconds: 100_000_000)
            }
            throw SwitchError.verification
        }
    }

    static func run(_ arguments: [String]) async -> Int32 {
        let reply: [String: Any]
        let status: Int32
        do {
            reply = try await execute(AgentCommand(arguments))
            status = 0
        } catch {
            let failure = AgentFailure(error)
            reply = ["ok": false, "code": failure.code, "message": failure.message]
            status = 1
        }
        do {
            var data = try JSONSerialization.data(withJSONObject: reply, options: [.sortedKeys])
            data.append(0x0a)
            try FileHandle.standardOutput.write(contentsOf: data)
        } catch { return 1 }
        return status
    }
}
