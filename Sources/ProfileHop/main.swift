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
    private var installingCLI = false

    func applicationDidFinishLaunching(_ notification: Notification) {
        let options = CommandLine.arguments
        if let index = options.firstIndex(of: "--language-settings"), options.indices.contains(index + 1),
           let pid = Int32(options[index + 1]), let previous = NSRunningApplication(processIdentifier: pid),
           previous.bundleURL == Bundle.main.bundleURL {
            // Let Launch Services finish opening this instance before the old one quits.
            Task { @MainActor in
                let deadline = Date().addingTimeInterval(10)
                while !previous.isTerminated && Date() < deadline {
                    try? await Task.sleep(nanoseconds: 100_000_000)
                }
                self.startApplication()
            }
        } else {
            startApplication()
        }
    }

    private func startApplication() {
        BundleUpdater.cleanupPreviousBundle(targetApp: Bundle.main.bundleURL)
        let others = NSRunningApplication.runningApplications(withBundleIdentifier: Bundle.main.bundleIdentifier ?? "com.lucas.ProfileHop")
            .filter { $0.processIdentifier != ProcessInfo.processInfo.processIdentifier && $0.activationPolicy != .prohibited }
        if let existing = others.first {
            existing.activate(options: [.activateIgnoringOtherApps])
            NSApp.terminate(nil)
            return
        }
        NSApp.setActivationPolicy(.accessory)
        model = AppModel()
        model.showPanel = { [weak self] in self?.presentPanel() }
        model.hidePanel = { [weak self] in self?.dismissPanel() }
        model.showSettings = { [weak self] in self?.presentSettings() }
        model.syncPanelWindow = { [weak self] in self?.syncPanelWindow() }
        model.onPermissionsCompleted = { [weak self] in self?.completePermissionsTransition() }
        model.changeLanguage = { [weak self] in self?.reopen(in: $0) }
        model.didChange = { [weak self] in self?.refreshMenu() }
        updates.start()
        setupMainMenu()
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        statusItem.button?.toolTip = L10n.text("Chrome Profile Pilot · %@", model.launcher.label)
        updateNotice = updates.$availableVersion.sink { [weak self] version in
            guard let self else { return }
            self.statusItem.button?.image = StatusBarIcon.image(updateAvailable: version != nil)
            self.rebuildMenu(updateVersion: version)
        }
        panel = SearchPanel(contentRect: NSRect(x: 0, y: 0, width: 584, height: 437),
            styleMask: [.borderless], backing: .buffered, defer: false)
        panel.title = "Chrome Profile Pilot"
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.isReleasedWhenClosed = false
        panel.isMovableByWindowBackground = true
        panel.hidesOnDeactivate = false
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
                if modifiers == .command && event.keyCode == 13 { self.dismissPanel(); return nil }
                return event
            }
            if self.model.showingPermissions {
                if modifiers == .command, event.charactersIgnoringModifiers?.lowercased() == "o", !self.model.trusted {
                    self.model.openAccessibilitySettings()
                    return nil
                }
                if modifiers.isEmpty && event.keyCode == 53 { self.dismissPanel(); return nil }
                if modifiers == .command && event.keyCode == 13 { self.dismissPanel(); return nil }
                return event
            }
            // Let the input method consume arrows, Return and Escape while choosing a candidate.
            if let editor = self.panel.firstResponder as? NSTextInputClient, editor.hasMarkedText() { return event }
            if modifiers == .command {
                switch event.charactersIgnoringModifiers?.lowercased() {
                case "p": self.model.openProfilePicker(); return nil
                case "o" where !self.model.trusted: self.model.openAccessibilitySettings(); return nil
                default: break
                }
            }
            guard modifiers.isEmpty else { return event }
            switch event.keyCode {
            case 53: self.dismissPanel()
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
                self.model.pollPermissions(checkFileAccess: self.panel.isVisible)
            }
        }
        if !UserDefaults.standard.bool(forKey: "hasLaunched") {
            UserDefaults.standard.set(true, forKey: "hasLaunched")
            presentPanel()
        }
        if CommandLine.arguments.contains("--show") { presentPanel() }
        if CommandLine.arguments.contains("--language-settings") {
            model.settingsSection = .general
            presentSettings()
        } else if !model.shortcutProblems.isEmpty {
            presentSettings()
        }
    }

    private func reopen(in language: AppLanguage) {
        guard language != model.language, !model.isChangingLanguage else { return }
        let previous = model.language
        model.isChangingLanguage = true
        model.language = language
        language.save()
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.createsNewApplicationInstance = true
        configuration.arguments = ["--language-settings", String(ProcessInfo.processInfo.processIdentifier)]
        Task { @MainActor in
            do {
                _ = try await NSWorkspace.shared.openApplication(at: Bundle.main.bundleURL, configuration: configuration)
                NSApp.terminate(nil)
            } catch {
                previous.save()
                model.language = previous
                model.isChangingLanguage = false
                model.message = L10n.text("Couldn’t reopen the app. Try again.")
                presentPanel()
            }
        }
    }

    func setupMainMenu() {
        let menu = NSMenu()
        let root = NSMenuItem()
        let appMenu = NSMenu()
        let add = NSMenuItem(title: L10n.text("Add profile…"), action: #selector(addProfile), keyEquivalent: "n")
        add.target = self
        appMenu.addItem(add)
        appMenu.addItem(.separator())
        let settings = NSMenuItem(title: L10n.text("Settings…"), action: #selector(openSettings), keyEquivalent: ",")
        settings.target = self
        appMenu.addItem(settings)
        appMenu.addItem(cliMenuItem())
        appMenu.addItem(updateMenuItem(version: nil))
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: L10n.text("Quit Chrome Profile Pilot"), action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        root.submenu = appMenu
        menu.addItem(root)
        let edit = NSMenuItem(title: L10n.text("Edit"), action: nil, keyEquivalent: "")
        let editMenu = NSMenu(title: L10n.text("Edit"))
        editMenu.addItem(withTitle: L10n.text("Cut"), action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        editMenu.addItem(withTitle: L10n.text("Copy"), action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        editMenu.addItem(withTitle: L10n.text("Paste"), action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        editMenu.addItem(withTitle: L10n.text("Select All"), action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        edit.submenu = editMenu
        menu.addItem(edit)
        NSApp.mainMenu = menu
    }

    private func refreshMenu() { rebuildMenu(updateVersion: updates.availableVersion) }

    private func cliMenuItem() -> NSMenuItem {
        let item = NSMenuItem(title: L10n.text("Install Command Line Tool…"), action: #selector(installCLI), keyEquivalent: "")
        item.target = self
        return item
    }

    private func updateMenuItem(version: String?) -> NSMenuItem {
        let item = NSMenuItem(title: version.map { L10n.text("Update to %@", $0) } ?? L10n.text("Check for updates…"),
                              action: #selector(checkForUpdates), keyEquivalent: "")
        item.target = self
        return item
    }

    private func rebuildMenu(updateVersion: String?) {
        guard statusItem != nil else { return }
        let menu = statusItem.menu ?? NSMenu()
        menu.delegate = self
        menu.removeAllItems()
        let search = NSMenuItem(title: L10n.text("Search profiles…  %@", model.launcher.label), action: #selector(openSearch), keyEquivalent: "")
        search.target = self
        menu.addItem(search)
        let add = NSMenuItem(title: L10n.text("Add profile…"), action: #selector(addProfile), keyEquivalent: "n")
        add.target = self
        add.image = NSImage(systemSymbolName: "person.badge.plus", accessibilityDescription: nil)
        menu.addItem(add)
        let manage = NSMenuItem(title: L10n.text("Manage profiles…"), action: #selector(openProfilePicker), keyEquivalent: "")
        manage.target = self
        manage.image = NSImage(systemSymbolName: "person.2", accessibilityDescription: nil)
        menu.addItem(manage)
        menu.addItem(.separator())
        if model.fileAccessDenied {
            let access = NSMenuItem(title: L10n.text("Chrome data access required…"), action: #selector(openSearch), keyEquivalent: "")
            access.target = self
            access.image = NSImage(systemSymbolName: "exclamationmark.triangle", accessibilityDescription: nil)
            menu.addItem(access)
        }
        if !model.registeredProfileSlots.isEmpty {
            menu.addItem(.profileShortcutHint(modifiers: model.directModifiers))
        }
        for profile in model.profiles {
            let item = NSMenuItem.profile(profile, slot: model.registeredProfileSlots[profile.id], action: #selector(selectProfile(_:)))
            item.target = self
            if let avatar = model.avatars[profile.id]?.copy() as? NSImage {
                avatar.size = NSSize(width: 20, height: 20)
                item.image = avatar
            }
            menu.addItem(item)
        }
        menu.addItem(.separator())
        let settings = NSMenuItem(title: L10n.text("Settings…"), action: #selector(openSettings), keyEquivalent: ",")
        settings.target = self
        menu.addItem(settings)
        menu.addItem(cliMenuItem())
        menu.addItem(updateMenuItem(version: updateVersion))
        let refresh = NSMenuItem(title: L10n.text("Refresh profiles"), action: #selector(refreshProfiles), keyEquivalent: "")
        refresh.target = self
        menu.addItem(refresh)
        menu.addItem(.separator())
        menu.addItem(withTitle: L10n.text("Quit Chrome Profile Pilot"), action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        if statusItem.menu !== menu { statusItem.menu = menu }
        statusItem.button?.toolTip = L10n.text("Chrome Profile Pilot · %@", model.launcher.label)
    }

    func menuWillOpen(_ menu: NSMenu) {
        guard menu === statusItem?.menu, model.fileAccessDenied || !model.trusted else { return }
        model.refresh()
    }

    func presentPanel() {
        guard panel != nil else { return }
        if !panel.isVisible { model.query = ""; model.selectedIndex = 0 }
        model.showingSettings = false
        panel.title = "Chrome Profile Pilot"
        showPalette(openingPanel: true)
        if !model.showingPermissions {
            NotificationCenter.default.post(name: .focusProfileSearch, object: nil)
        }
    }

    private func showPalette(openingPanel: Bool = false) {
        let wasVisible = panel.isVisible
        model.refresh(openingPanel: openingPanel)
        syncPanelWindow()
        if !wasVisible {
            let screen = NSScreen.screens.first(where: { NSMouseInRect(NSEvent.mouseLocation, $0.frame, false) }) ?? NSScreen.main
            if let screen {
                let area = screen.visibleFrame
                let desiredY = area.midY - panel.frame.height / 2 + 52
                let topLimit = area.maxY - panel.frame.height
                panel.setFrameOrigin(NSPoint(x: area.midX - panel.frame.width / 2,
                                             y: max(area.minY, min(desiredY, topLimit))))
            }
        }
        NSApp.activate(ignoringOtherApps: true)
        panel.makeKeyAndOrderFront(nil)
    }

    private func syncPanelWindow() {
        guard panel != nil else { return }
        panel.level = model.shouldKeepPanelOpen ? .normal : .floating
    }

    private func dismissPanel() {
        model.awaitingPermission = false
        syncPanelWindow()
        panel.orderOut(nil)
    }

    private func completePermissionsTransition() {
        syncPanelWindow()
        guard panel.isVisible else { return }
        NSApp.activate(ignoringOtherApps: true)
        panel.makeKeyAndOrderFront(nil)
        if !model.showingSettings {
            NotificationCenter.default.post(name: .focusProfileSearch, object: nil)
        }
    }

    func presentSettings() {
        model.showingSettings = true
        panel.title = L10n.text("Chrome Profile Pilot Settings")
        showPalette()
        if !model.shortcutProblems.isEmpty {
            NotificationCenter.default.post(name: .showShortcutConflicts, object: nil)
        }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool { presentPanel(); return true }
    func applicationDidBecomeActive(_ notification: Notification) { model?.refresh() }
    func windowDidBecomeKey(_ notification: Notification) {
        guard notification.object as? NSWindow === panel else { return }
        if model.fileAccessDenied || !model.trusted { model.refresh() }
        // AppKit can finish assigning the initial responder after presenting a panel.
        DispatchQueue.main.async { [weak self] in
            guard let self, self.panel.isKeyWindow, !self.model.showingSettings, !self.model.showingPermissions else { return }
            NotificationCenter.default.post(name: .focusProfileSearch, object: nil)
        }
    }
    func windowDidResignKey(_ notification: Notification) {
        guard notification.object as? NSWindow === panel else { return }
        if !model.shouldKeepPanelOpen {
            dismissPanel()
        }
    }
    @objc func openSearch() { presentPanel() }
    @objc func openSettings() { presentSettings() }
    @objc func checkForUpdates() { updates.check() }

    @objc private func installCLI() {
        guard !installingCLI, CLIInstallation.installedLink == nil else { return }
        installingCLI = true
        Task {
            let result = await Task.detached { CLIInstallation.install() }.value
            installingCLI = false
            let alert = NSAlert()
            switch result {
            case .installed:
                alert.messageText = L10n.text("Command Line Tool Installed")
                alert.informativeText = L10n.text("Run chrome-profile-pilot list in Terminal to see your profiles.")
            case .failed(let message):
                alert.alertStyle = .warning
                alert.messageText = L10n.text("Couldn’t install the command line tool.")
                alert.informativeText = message
            case .cancelled: return
            }
            alert.addButton(withTitle: L10n.text("OK"))
            NSApp.activate(ignoringOtherApps: true)
            alert.runModal()
        }
    }

    func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        if menuItem.action == #selector(installCLI) {
            let installed = CLIInstallation.installedLink
            menuItem.state = installed == nil ? .off : .on
            menuItem.toolTip = installed?.path
            if installed != nil {
                menuItem.title = L10n.text("Command Line Tool Installed")
                return false
            }
            menuItem.title = installingCLI ? L10n.text("Installing Command Line Tool…") : L10n.text("Install Command Line Tool…")
            return !installingCLI
        }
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
if arguments.dropFirst().first == "--agent" {
    let app = NSApplication.shared
    app.setActivationPolicy(.prohibited)
    Task { @MainActor in exit(await AgentCLI.run(Array(arguments.dropFirst(2)))) }
    app.run()
    exit(1)
}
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
    print("Chrome: \(NSWorkspace.shared.urlForApplication(withBundleIdentifier: ChromeSwitcher.bundleID)?.path ?? L10n.text("Not installed"))")
    print(L10n.text("Accessibility: %@", AXIsProcessTrusted() ? L10n.text("Enabled") : L10n.text("Enable in System Settings")))
    do { print(L10n.text("Profiles: %@", String(try ProfileCatalog.load().count))) }
    catch { print(L10n.text("Profiles: %@", error.localizedDescription)); exit(1) }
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
            print(L10n.text("Switched to %@", target.name))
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
