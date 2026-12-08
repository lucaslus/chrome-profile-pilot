import AppKit
import SwiftUI
import Carbon
import ApplicationServices

import ProfileCore

final class AppModel: ObservableObject {
    @Published var profiles: [ChromeProfile] = []
    @Published var avatars: [String: NSImage] = [:]
    @Published var settingsSection = SettingsSection.shortcuts
    @Published var language = AppLanguage.selected
    @Published var isChangingLanguage = false
    var changeLanguage: ((AppLanguage) -> Void)?
    @Published var showingSettings = false
    @Published var query = ""
    @Published var selectedIndex = 0
    @Published var message: String?
    @Published var catalogError: String?
    @Published var shortcutProblems: [String] = []
    @Published var permissionTarget: String?
    @Published var trusted = AXIsProcessTrusted() {
        didSet { if trusted && permissionTarget != nil { permissionTarget = nil } }
    }
    @Published var isSwitching = false
    @Published var launcher: KeyBinding
    @Published var directModifiers: UInt32
    var showPanel: (() -> Void)?
    var hidePanel: (() -> Void)?
    var showSettings: (() -> Void)?
    var didChange: (() -> Void)?
    private(set) var registeredProfileSlots: [String: Int] = [:]
    private let hotKeys = HotKeyManager()
    private let defaults = UserDefaults.standard
    private var pendingProfiles: [ChromeProfile] = []

    init() {
        if let data = defaults.data(forKey: "launcher"), let value = try? JSONDecoder().decode(KeyBinding.self, from: data) {
            launcher = value
        } else { launcher = .launcher }
        directModifiers = defaults.object(forKey: "directModifiers") as? UInt32 ?? UInt32(controlKey | optionKey)
        refresh()
    }

    var filtered: [ChromeProfile] { profiles.filter { $0.matches(query) } }
    func slot(_ profile: ChromeProfile) -> Int? {
        guard let index = profiles.firstIndex(where: { $0.id == profile.id }), index < 9 else { return nil }
        return index + 1
    }
    func slotLabel(_ profile: ChromeProfile) -> String {
        slot(profile).map { KeyBinding.modifierLabel(directModifiers) + String($0) } ?? ""
    }

    func refresh() {
        do {
            let catalog = try ProfileCatalog.load()
            let storedIDs = Set(catalog.map(\.id))
            pendingProfiles = pendingProfiles.filter { !storedIDs.contains($0.id) }
                .compactMap { ProfileCatalog.createdProfile(directory: $0.id) }
            profiles = ProfileCatalog.order(catalog + pendingProfiles, preferred: defaults.stringArray(forKey: "profileOrder") ?? [])
            avatars = Dictionary(uniqueKeysWithValues: profiles.compactMap { profile -> (String, NSImage)? in
                guard let url = ProfileCatalog.avatarURL(for: profile),
                      let attributes = try? FileManager.default.attributesOfItem(atPath: url.path),
                      let bytes = attributes[.size] as? NSNumber, bytes.intValue <= 5_000_000,
                      let image = NSImage(contentsOf: url) else { return nil }
                return (profile.id, image)
            })
            defaults.set(profiles.map(\.id), forKey: "profileOrder")
            catalogError = nil
        } catch {
            profiles = []
            avatars = [:]
            catalogError = error is ProfileError ? error.localizedDescription : L10n.text("Couldn’t load profiles. %@", error.localizedDescription)
        }
        trusted = AXIsProcessTrusted()
        selectedIndex = min(selectedIndex, max(0, filtered.count - 1))
        configureHotKeys()
        didChange?()
    }

    func configureHotKeys() {
        hotKeys.clear()
        registeredProfileSlots.removeAll()
        shortcutProblems = []
        if !hotKeys.register(launcher, id: 1, action: { [weak self] in self?.showPanel?() }) {
            shortcutProblems.append(L10n.text("%@ is in use. Choose another shortcut.", launcher.label))
        }
        for (index, profile) in profiles.prefix(9).enumerated() {
            let binding = KeyBinding(keyCode: KeyBinding.digitCodes[index], modifiers: directModifiers)
            if hotKeys.register(binding, id: UInt32(index + 10), action: { [weak self] in self?.chooseID(profile.id) }) {
                registeredProfileSlots[profile.id] = index + 1
            } else {
                shortcutProblems.append(L10n.text("%@ is unavailable. Change the number shortcut modifiers.", binding.label))
            }
        }
    }

    func pauseHotKeys(_ paused: Bool) {
        if paused {
            hotKeys.clear()
            registeredProfileSlots.removeAll()
        } else {
            configureHotKeys()
        }
        didChange?()
    }

    func updateLauncher(_ binding: KeyBinding) {
        launcher = binding
        defaults.set(try? JSONEncoder().encode(binding), forKey: "launcher")
        configureHotKeys()
        didChange?()
    }

    func updateDirectModifiers(_ value: UInt32) {
        directModifiers = value
        defaults.set(value, forKey: "directModifiers")
        configureHotKeys()
        didChange?()
    }

    func move(_ profile: ChromeProfile, by delta: Int) {
        guard let index = profiles.firstIndex(where: { $0.id == profile.id }), profiles.indices.contains(index + delta) else { return }
        profiles.swapAt(index, index + delta)
        defaults.set(profiles.map(\.id), forKey: "profileOrder")
        configureHotKeys()
        didChange?()
    }

    func chooseSelected() {
        guard filtered.indices.contains(selectedIndex) else { NSSound.beep(); return }
        chooseID(filtered[selectedIndex].id)
    }

    func openProfilePicker() {
        performChromeAction { try await ChromeSwitcher().openProfilePicker() }
    }

    func addProfile() {
        performChromeAction {
            let created = try await ChromeSwitcher().addProfile()
            self.pendingProfiles.append(created)
            self.refresh()
        }
    }

    private func performChromeAction(_ action: @escaping @MainActor () async throws -> Void) {
        guard !isSwitching else { return }
        isSwitching = true
        message = nil
        hidePanel?()
        Task { @MainActor in
            defer { self.isSwitching = false }
            do {
                try await action()
            } catch {
                self.message = error.localizedDescription
                self.showPanel?()
            }
        }
    }

    func chooseID(_ id: String) {
        guard !isSwitching else { return }
        permissionTarget = nil
        // Re-read before every switch, but preserve this shortcut's target ID.
        refresh()
        guard let profile = profiles.first(where: { $0.id == id }) else {
            message = catalogError ?? L10n.text("Profile removed. Refresh the list.")
            showPanel?()
            return
        }
        isSwitching = true
        message = nil
        if trusted { hidePanel?() }
        Task { @MainActor in
            defer { self.isSwitching = false }
            do {
                try await ChromeSwitcher().switchTo(profile, profiles: self.profiles)
            } catch SwitchError.permission {
                self.permissionTarget = profile.name
                self.trusted = AXIsProcessTrusted()
                self.showPanel?()
            } catch {
                self.message = error.localizedDescription
                self.showPanel?()
            }
        }
    }

    func permission() {
        ChromeSwitcher.requestPermission()
    }
}
