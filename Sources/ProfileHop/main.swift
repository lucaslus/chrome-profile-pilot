import AppKit
import SwiftUI
import Combine
import ApplicationServices
import ProfileCore

final class SearchPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate, NSMenuDelegate, NSMenuItemValidation {
    private var model: AppModel!
    private var statusItem: NSStatusItem!
    private var panel: SearchPanel!
    private let updates = AppUpdates()
    private var updateNotice: AnyCancellable?
    private var keyMonitor: Any?
    private var permissionTimer: Timer?

    func applicationDidFinishLaunching(_ notification: Notification) {
        let others = NSRunningApplication.runningApplications(withBundleIdentifier: Bundle.main.bundleIdentifier ?? "com.lucas.ProfileHop")
            .filter { $0.processIdentifier != ProcessInfo.processInfo.processIdentifier }
        if let existing = others.first {
            existing.activate(options: [.activateIgnoringOtherApps])
            NSApp.terminate(nil)
            return
        }
        NSApp.setActivationPolicy(.accessory)
        model = AppModel()
        model.showPanel = { [weak self] in self?.presentPanel() }
        model.hidePanel = { [weak self] in self?.panel.orderOut(nil) }
        model.showSettings = { [weak self] in self?.presentSettings() }
        model.didChange = { [weak self] in self?.refreshMenu() }
        updates.start()
        setupMainMenu()
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        statusItem.button?.toolTip = "Chrome Profile Pilot · \(model.launcher.label) 切换 Chrome Profile"
        updateNotice = updates.$availableVersion.sink { [weak self] version in
            guard let self else { return }
            let symbol = version == nil ? "person.2.crop.square.stack" : "arrow.down.circle.fill"
            self.statusItem.button?.image = NSImage(systemSymbolName: symbol, accessibilityDescription: "Chrome Profile Pilot")
            self.rebuildMenu(updateVersion: version)
        }
        panel = SearchPanel(contentRect: NSRect(x: 0, y: 0, width: 584, height: 437),
            styleMask: [.borderless], backing: .buffered, defer: false)
        panel.title = "Chrome Profile Pilot · 切换 Chrome Profile"
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.isReleasedWhenClosed = false
        panel.isMovableByWindowBackground = true
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.delegate = self
        panel.contentView = NSHostingView(rootView: PilotPanelContents(model: model).environmentObject(updates))
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, self.panel.isKeyWindow else { return event }
            let modifiers = event.modifierFlags.intersection([.command, .control, .option, .shift])
            if self.model.showingSettings {
                if let recorder = self.panel.firstResponder as? RecorderButton, recorder.recording { return event }
                if modifiers.isEmpty && event.keyCode == 53 { self.presentPanel(); return nil }
                if modifiers == .command && event.keyCode == 13 { self.panel.orderOut(nil); return nil }
                return event
            }
            // Let the input method consume arrows, Return and Escape while choosing a candidate.
            if let editor = self.panel.firstResponder as? NSTextInputClient, editor.hasMarkedText() { return event }
            if modifiers == .command {
                switch event.charactersIgnoringModifiers?.lowercased() {
                case "p": self.model.openProfilePicker(); return nil
                case "o" where !self.model.trusted: self.model.permission(); return nil
                default: break
                }
            }
            guard modifiers.isEmpty else { return event }
            switch event.keyCode {
            case 53: self.panel.orderOut(nil)
            case 125: self.model.selectedIndex = min(self.model.selectedIndex + 1, max(0, self.model.filtered.count - 1))
            case 126: self.model.selectedIndex = max(0, self.model.selectedIndex - 1)
            case 36, 76: self.model.chooseSelected()
            default: return event
            }
            return nil
        }
        permissionTimer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                let trusted = AXIsProcessTrusted()
                if self.model.trusted != trusted { self.model.trusted = trusted }
            }
        }
        if !UserDefaults.standard.bool(forKey: "hasLaunched") {
            UserDefaults.standard.set(true, forKey: "hasLaunched")
            presentPanel()
        }
        if CommandLine.arguments.contains("--show") { presentPanel() }
        if !model.shortcutProblems.isEmpty { presentSettings() }
    }

    func setupMainMenu() {
        let menu = NSMenu()
        let root = NSMenuItem()
        let appMenu = NSMenu()
        let add = NSMenuItem(title: "添加 Profile 并登录新账号…", action: #selector(addProfile), keyEquivalent: "n")
        add.target = self
        appMenu.addItem(add)
        appMenu.addItem(.separator())
        let settings = NSMenuItem(title: "设置…", action: #selector(openSettings), keyEquivalent: ",")
        settings.target = self
        appMenu.addItem(settings)
        appMenu.addItem(updateMenuItem(version: nil))
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "退出 Chrome Profile Pilot", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        root.submenu = appMenu
        menu.addItem(root)
        let edit = NSMenuItem(title: "编辑", action: nil, keyEquivalent: "")
        let editMenu = NSMenu(title: "编辑")
        editMenu.addItem(withTitle: "剪切", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        editMenu.addItem(withTitle: "拷贝", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        editMenu.addItem(withTitle: "粘贴", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        editMenu.addItem(withTitle: "全选", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        edit.submenu = editMenu
        menu.addItem(edit)
        NSApp.mainMenu = menu
    }

    private func refreshMenu() { rebuildMenu(updateVersion: updates.availableVersion) }

    private func updateMenuItem(version: String?) -> NSMenuItem {
        let item = NSMenuItem(title: version.map { "查看更新 · " + $0 } ?? "检查更新…",
                              action: #selector(checkForUpdates), keyEquivalent: "")
        item.target = self
        return item
    }

    private func rebuildMenu(updateVersion: String?) {
        guard statusItem != nil else { return }
        let menu = NSMenu()
        let search = NSMenuItem(title: "搜索 Profile…  \(model.launcher.label)", action: #selector(openSearch), keyEquivalent: "")
        search.target = self
        menu.addItem(search)
        let add = NSMenuItem(title: "添加 Profile 并登录新账号…", action: #selector(addProfile), keyEquivalent: "n")
        add.target = self
        add.image = NSImage(systemSymbolName: "person.badge.plus", accessibilityDescription: nil)
        menu.addItem(add)
        let manage = NSMenuItem(title: "管理 Profile…", action: #selector(openProfilePicker), keyEquivalent: "")
        manage.target = self
        manage.image = NSImage(systemSymbolName: "person.2", accessibilityDescription: nil)
        menu.addItem(manage)
        menu.addItem(.separator())
        for profile in model.profiles {
            let label = model.slotLabel(profile)
            let item = NSMenuItem(title: profile.name + (label.isEmpty ? "" : "    \(label)"), action: #selector(selectProfile(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = profile.id
            if let avatar = model.avatars[profile.id]?.copy() as? NSImage {
                avatar.size = NSSize(width: 20, height: 20)
                item.image = avatar
            }
            menu.addItem(item)
        }
        menu.addItem(.separator())
        let settings = NSMenuItem(title: "设置快捷键与顺序…", action: #selector(openSettings), keyEquivalent: ",")
        settings.target = self
        menu.addItem(settings)
        menu.addItem(updateMenuItem(version: updateVersion))
        let refresh = NSMenuItem(title: "刷新 Profile", action: #selector(refreshProfiles), keyEquivalent: "")
        refresh.target = self
        menu.addItem(refresh)
        menu.addItem(.separator())
        menu.addItem(withTitle: "退出 Chrome Profile Pilot", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        statusItem.menu = menu
        statusItem.button?.toolTip = "Chrome Profile Pilot · \(model.launcher.label) 切换 Chrome Profile"
    }

    func presentPanel() {
        guard panel != nil else { return }
        if !panel.isVisible { model.query = ""; model.selectedIndex = 0 }
        model.showingSettings = false
        panel.title = "Chrome Profile Pilot · 切换 Chrome Profile"
        showPalette()
        NotificationCenter.default.post(name: .focusProfileSearch, object: nil)
    }

    private func showPalette() {
        model.refresh()
        let screen = NSScreen.screens.first(where: { NSMouseInRect(NSEvent.mouseLocation, $0.frame, false) }) ?? NSScreen.main
        if let screen {
            let area = screen.visibleFrame
            let desiredY = area.midY - panel.frame.height / 2 + 52
            let topLimit = area.maxY - panel.frame.height
            panel.setFrameOrigin(NSPoint(x: area.midX - panel.frame.width / 2,
                                         y: max(area.minY, min(desiredY, topLimit))))
        }
        NSApp.activate(ignoringOtherApps: true)
        panel.makeKeyAndOrderFront(nil)
    }

    func presentSettings() {
        model.showingSettings = true
        panel.title = "Chrome Profile Pilot 设置"
        showPalette()
        if !model.shortcutProblems.isEmpty {
            NotificationCenter.default.post(name: .showShortcutConflicts, object: nil)
        }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool { presentPanel(); return true }
    func applicationDidBecomeActive(_ notification: Notification) { model?.refresh() }
    func windowDidBecomeKey(_ notification: Notification) {
        guard notification.object as? NSWindow === panel else { return }
        // AppKit can finish assigning the initial responder after presenting a panel.
        DispatchQueue.main.async { [weak self] in
            guard let self, self.panel.isKeyWindow, !self.model.showingSettings else { return }
            NotificationCenter.default.post(name: .focusProfileSearch, object: nil)
        }
    }
    func windowDidResignKey(_ notification: Notification) {
        if notification.object as? NSWindow === panel { panel.orderOut(nil) }
    }
    @objc func openSearch() { presentPanel() }
    @objc func openSettings() { presentSettings() }
    @objc func checkForUpdates() { updates.check() }

    func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        if menuItem.action == #selector(checkForUpdates) { return updates.canCheck }
        return true
    }
    @objc func refreshProfiles() { model.refresh() }
    @objc func addProfile() { model.addProfile() }
    @objc func openProfilePicker() { model.openProfilePicker() }
    @objc func selectProfile(_ sender: NSMenuItem) {
        if let id = sender.representedObject as? String { model.chooseID(id) }
    }
}

let arguments = CommandLine.arguments
if arguments.contains("--list") {
    do {
        let profiles = try ProfileCatalog.load(savedOrder: UserDefaults.standard.stringArray(forKey: "profileOrder") ?? [])
        let data = try JSONSerialization.data(withJSONObject: profiles.enumerated().map {
            ["slot": $0.offset + 1, "directory": $0.element.directory, "name": $0.element.name] as [String: Any]
        }, options: [.prettyPrinted, .sortedKeys])
        print(String(decoding: data, as: UTF8.self))
        exit(0)
    } catch { fputs("\(error.localizedDescription)\n", stderr); exit(1) }
}
if arguments.contains("--doctor") {
    print("Chrome: \(NSWorkspace.shared.urlForApplication(withBundleIdentifier: ChromeSwitcher.bundleID)?.path ?? "not installed")")
    print("Accessibility: \(AXIsProcessTrusted() ? "granted" : "required — enable Chrome Profile Pilot in System Settings > Privacy & Security > Accessibility")")
    do { print("Profiles: \(try ProfileCatalog.load().count)") }
    catch { print("Profiles: \(error.localizedDescription)"); exit(1) }
    exit(AXIsProcessTrusted() ? 0 : 2)
}
if let index = arguments.firstIndex(of: "--switch"), arguments.indices.contains(index + 1) {
    let app = NSApplication.shared
    app.setActivationPolicy(.prohibited)
    Task { @MainActor in
        do {
            let profiles = try ProfileCatalog.load()
            guard let target = profiles.first(where: { $0.id == arguments[index + 1] }) else { throw ProfileError.missingProfiles }
            try await ChromeSwitcher().switchTo(target, profiles: profiles)
            print("Switched to \(target.name)")
            exit(0)
        } catch { fputs("\(error.localizedDescription)\n", stderr); exit(1) }
    }
    app.run()
} else {
    MainActor.assumeIsolated {
        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        withExtendedLifetime(delegate) { app.run() }
    }
}
