import AppKit
import SwiftUI
import Carbon
import ProfileCore
import ServiceManagement

enum SettingsSection: String, CaseIterable, Identifiable {
    case shortcuts = "Shortcuts"
    case profiles = "Profile order"
    case general = "General"
    var id: Self { self }
}

struct SettingsView: View {
    @ObservedObject var model: AppModel
    @EnvironmentObject private var updates: AppUpdates
    @State private var loginEnabled = SMAppService.mainApp.status == .enabled
    @State private var loginError: String?

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 9) {
                IconControl(symbol: "chevron.left", label: L10n.text("Back to search")) { model.showPanel?() }
                Text(L10n.text("Settings")).font(.system(size: 18, weight: .medium))
                Spacer()
                IconControl(symbol: "xmark", label: L10n.text("Close settings")) { model.hidePanel?() }
            }.padding(.horizontal, 12).frame(height: 59)
            Divider()
            HStack(spacing: 3) {
                ForEach(SettingsSection.allCases) { item in
                    Button { model.settingsSection = item } label: {
                        HStack(spacing: 5) {
                            Text(L10n.text(item.rawValue))
                            if item == .shortcuts && !model.shortcutProblems.isEmpty {
                                Image(systemName: "exclamationmark.circle").foregroundStyle(.orange)
                            }
                        }.padding(.horizontal, 10).frame(height: 26)
                            .foregroundStyle(model.settingsSection == item ? PilotStyle.ink : PilotStyle.muted)
                            .background(model.settingsSection == item ? PilotStyle.selected : .clear, in: RoundedRectangle(cornerRadius: 6))
                            .contentShape(Rectangle())
                    }.buttonStyle(.plain).accessibilityAddTraits(model.settingsSection == item ? .isSelected : [])
                }
                Spacer()
                if model.settingsSection == .profiles {
                    IconControl(symbol: "arrow.clockwise", label: L10n.text("Refresh profiles")) { model.refresh() }
                }
            }.font(.system(size: 12, weight: .medium)).padding(.horizontal, 10).frame(height: 40)
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    switch model.settingsSection {
                    case .shortcuts: shortcuts
                    case .profiles: profileOrder
                    case .general: general
                    }
                }.padding(.horizontal, 19).padding(.bottom, 9)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }.id(model.settingsSection).frame(height: 297)
            Divider()
            HStack(spacing: 6) {
                Text("Chrome Profile Pilot")
                if let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String {
                    Text(verbatim: version).monospacedDigit()
                }
                Spacer()
                Button { model.showPanel?() } label: {
                    HStack(spacing: 6) { Text(L10n.text("Back to search")); KeyCap(text: "esc") }
                }.buttonStyle(.plain)
            }.font(.system(size: 11)).foregroundStyle(PilotStyle.muted)
                .padding(.horizontal, 18).frame(height: 40).background(PilotStyle.sidebar.opacity(0.68))
        }.onReceive(NotificationCenter.default.publisher(for: .showShortcutConflicts)) { _ in model.settingsSection = .shortcuts }
    }

    private func heading(_ title: String) -> some View {
        Text(title).font(.system(size: 11, weight: .medium)).foregroundStyle(PilotStyle.muted)
            .padding(.top, 8).padding(.bottom, 3)
    }

    @ViewBuilder private var shortcuts: some View {
        heading(L10n.text("Global shortcuts"))
        setting(L10n.text("Open search"), icon: "magnifyingglass") {
            ShortcutRecorder(binding: model.launcher, onRecording: { model.pauseHotKeys($0) },
                             onChange: { model.updateLauncher($0) })
                .fixedSize().padding(.horizontal, 8).frame(minWidth: 52, minHeight: 24)
                .modifier(ControlSurface())
        }
        setting(L10n.text("Switch with 1–9"), icon: "number") {
            Menu {
                ForEach(modifierOptions, id: \.value) { option in
                    Button {
                        model.updateDirectModifiers(option.value)
                    } label: {
                        if option.value == model.directModifiers { Label(option.name, systemImage: "checkmark") }
                        else { Text(option.name) }
                    }
                }
            } label: {
                Text(verbatim: KeyBinding.modifierLabel(model.directModifiers))
            }.menuStyle(.borderlessButton).fixedSize()
                .padding(.horizontal, 6).frame(minWidth: 52, minHeight: 24).modifier(ControlSurface())
                .help(L10n.text("Choose modifier keys"))
                .accessibilityLabel(L10n.text("Number shortcut modifiers")).accessibilityValue(KeyBinding.modifierLabel(model.directModifiers))
        }
        ForEach(model.shortcutProblems, id: \.self) { issue in
            Label(issue, systemImage: "exclamationmark.triangle").font(.callout).foregroundStyle(.orange)
        }
        Divider().padding(.vertical, 5)
        heading(L10n.text("In the search panel"))
        shortcut(L10n.text("Select a profile"), "↑↓")
        shortcut(L10n.text("Switch to selection"), "↵")
        shortcut(L10n.text("Add profile"), "⌘N")
        shortcut(L10n.text("Manage profiles"), "⌘P")
        if !model.trusted { shortcut(PrivacySettings.accessibilitySettingsLabel(), "⌘O") }
        shortcut(L10n.text("Close panel"), "esc")
    }

    private var modifierOptions: [(value: UInt32, name: String)] {
        [(UInt32(controlKey | optionKey), "⌃⌥  Control + Option"),
         (UInt32(optionKey | cmdKey), "⌥⌘  Option + Command"),
         (UInt32(controlKey | cmdKey), "⌃⌘  Control + Command"),
         (UInt32(controlKey | optionKey | cmdKey), "⌃⌥⌘  Control + Option + Command")]
    }

    private func shortcut(_ title: String, _ key: String) -> some View {
        HStack {
            Text(title).font(.system(size: 13))
            Spacer()
            KeyCap(text: key)
        }.frame(height: 29)
    }

    @ViewBuilder private var profileOrder: some View {
        heading(L10n.text("Number shortcuts use the first 9 profiles."))
        if model.fileAccessDenied {
            VStack(alignment: .leading, spacing: 8) {
                Text(model.isTranslocated
                     ? L10n.text("Move Chrome Profile Pilot to Applications before granting permissions.")
                     : L10n.text("Allow Google Chrome in Files & Folders"))
                    .font(.callout).foregroundStyle(PilotStyle.muted)
                    .fixedSize(horizontal: false, vertical: true)
                PermissionSettingsButton(accessibilityLabel: L10n.text("Open Files & Folders settings"),
                                         action: model.openFilesAndFoldersSettings)
            }.padding(.top, 6)
        } else if let error = model.catalogError { Text(error).font(.callout) }
        ForEach(Array(model.profiles.enumerated()), id: \.element.id) { index, profile in
            HStack(spacing: 10) {
                ProfileAvatar(profile: profile, image: model.avatars[profile.id], size: 27)
                Text(verbatim: profile.name).font(.system(size: 14, weight: .medium)).lineLimit(1)
                Text(verbatim: profile.displayDetail).font(.system(size: 12)).foregroundStyle(PilotStyle.muted).lineLimit(1)
                Spacer()
                if let slot = model.slot(profile) {
                    KeyCap(text: KeyBinding.modifierLabel(model.directModifiers) + String(slot))
                }
                HStack(spacing: 0) {
                    IconControl(symbol: "chevron.up", label: L10n.text("Move %@ up", profile.name)) { model.move(profile, by: -1) }
                        .disabled(index == 0)
                    IconControl(symbol: "chevron.down", label: L10n.text("Move %@ down", profile.name)) { model.move(profile, by: 1) }
                        .disabled(index == model.profiles.count - 1)
                }
            }.frame(height: 41)
        }
    }

    @ViewBuilder private var general: some View {
        setting(L10n.text("Language"), icon: "globe") {
            Picker(L10n.text("Language"), selection: Binding(get: { model.language }, set: { model.changeLanguage?($0) })) {
                ForEach(AppLanguage.allCases, id: \.self) { language in
                    Text(verbatim: language.title).tag(language)
                }
            }.labelsHidden().fixedSize().disabled(model.isChangingLanguage)
                .help(L10n.text("Changing the language reopens the app."))
        }
        Divider().padding(.vertical, 5)
        heading(L10n.text("Updates"))
        setting("GitHub Releases", icon: "arrow.down.circle") {
            if updates.isChecking || updates.isInstalling {
                HStack(spacing: 6) {
                    ProgressView().controlSize(.small)
                    Text(updates.statusMessage ?? L10n.text("Checking…"))
                        .font(.system(size: 12)).foregroundStyle(PilotStyle.muted)
                }
            } else {
                Button(updates.availableVersion.map { L10n.text("Update to %@", $0) } ?? L10n.text("Check for updates…")) { updates.check() }
                    .buttonStyle(.plain).padding(.horizontal, 8).frame(height: 24).modifier(ControlSurface())
                    .disabled(!updates.canCheck)
            }
        }
        setting(L10n.text("Check daily"), icon: "clock") {
            Toggle(L10n.text("Check daily"), isOn: Binding(get: { updates.automaticChecks }, set: updates.setAutomaticChecks))
                .toggleStyle(.switch).labelsHidden().controlSize(.small)
        }
        Divider().padding(.vertical, 5)
        heading(L10n.text("Startup"))
        setting(L10n.text("Open at login"), icon: "power") {
            Toggle(L10n.text("Open at login"), isOn: Binding(get: { loginEnabled }, set: setLoginEnabled))
                .toggleStyle(.switch).labelsHidden().controlSize(.small)
        }
        if let loginError { Text(loginError).font(.callout).foregroundStyle(.red) }
        Divider().padding(.vertical, 5)
        heading(L10n.text("Permissions"))
        setting(PrivacySettings.accessibilityTitle, icon: "hand.raised") {
            if model.trusted {
                PermissionStatusBadge()
            } else {
                PermissionSettingsButton(action: model.openAccessibilitySettings)
            }
        }
        if model.fileAccessDenied || !model.profiles.isEmpty {
            setting(L10n.text("Chrome data"), icon: "folder") {
                if !model.fileAccessDenied {
                    PermissionStatusBadge()
                } else {
                    PermissionSettingsButton(accessibilityLabel: L10n.text("Open Files & Folders settings"),
                                             action: model.openFilesAndFoldersSettings)
                }
            }
        }
    }

    private func setting<Control: View>(_ title: String, icon: String, @ViewBuilder control: () -> Control) -> some View {
        HStack(spacing: 9) {
            Image(systemName: icon).frame(width: 17).foregroundStyle(PilotStyle.muted).accessibilityHidden(true)
            Text(title).font(.system(size: 14, weight: .medium))
            Spacer()
            control()
        }.font(.system(size: 12)).frame(height: 40)
    }

    private func setLoginEnabled(_ enabled: Bool) {
        do {
            if enabled { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            loginError = nil
        } catch { loginError = error.localizedDescription }
        loginEnabled = SMAppService.mainApp.status == .enabled
    }
}

private struct ControlSurface: ViewModifier {
    func body(content: Content) -> some View {
        content.foregroundStyle(PilotStyle.ink)
            .background(PilotStyle.key, in: RoundedRectangle(cornerRadius: 5))
            .overlay { RoundedRectangle(cornerRadius: 5).strokeBorder(PilotStyle.border, lineWidth: 0.6).allowsHitTesting(false) }
    }
}

extension Notification.Name {
    static let showShortcutConflicts = Notification.Name("showShortcutConflicts")
}
