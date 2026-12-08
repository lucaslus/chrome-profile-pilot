import AppKit
import SwiftUI
import Carbon
import ProfileCore
import ServiceManagement

private enum SettingsSection: String, CaseIterable, Identifiable {
    case shortcuts = "快捷键"
    case profiles = "Profile 顺序"
    case general = "通用"
    var id: Self { self }
}

struct SettingsView: View {
    @ObservedObject var model: AppModel
    @EnvironmentObject private var updates: AppUpdates
    @State private var section = SettingsSection.shortcuts
    @State private var loginEnabled = SMAppService.mainApp.status == .enabled
    @State private var loginError: String?

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 9) {
                IconControl(symbol: "chevron.left", label: "返回搜索") { model.showPanel?() }
                Text("设置").font(.system(size: 18, weight: .medium))
                Spacer()
                IconControl(symbol: "xmark", label: "关闭设置") { model.hidePanel?() }
            }.padding(.horizontal, 12).frame(height: 59)
            Divider()
            HStack(spacing: 3) {
                ForEach(SettingsSection.allCases) { item in
                    Button { section = item } label: {
                        HStack(spacing: 5) {
                            Text(item.rawValue)
                            if item == .shortcuts && !model.shortcutProblems.isEmpty {
                                Image(systemName: "exclamationmark.circle").foregroundStyle(.orange)
                            }
                        }.padding(.horizontal, 10).frame(height: 26)
                            .foregroundStyle(section == item ? PilotStyle.ink : PilotStyle.muted)
                            .background(section == item ? PilotStyle.selected : .clear, in: RoundedRectangle(cornerRadius: 6))
                            .contentShape(Rectangle())
                    }.buttonStyle(.plain).accessibilityAddTraits(section == item ? .isSelected : [])
                }
                Spacer()
                if section == .profiles {
                    IconControl(symbol: "arrow.clockwise", label: "刷新 Profile") { model.refresh() }
                }
            }.font(.system(size: 12, weight: .medium)).padding(.horizontal, 10).frame(height: 40)
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    switch section {
                    case .shortcuts: shortcuts
                    case .profiles: profileOrder
                    case .general: general
                    }
                }.padding(.horizontal, 19).padding(.bottom, 9)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }.id(section).frame(height: 297)
            Divider()
            HStack(spacing: 6) {
                Text("Chrome Profile Pilot")
                if let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String {
                    Text(verbatim: version).monospacedDigit()
                }
                Spacer()
                Button { model.showPanel?() } label: {
                    HStack(spacing: 6) { Text("返回搜索"); KeyCap(text: "esc") }
                }.buttonStyle(.plain)
            }.font(.system(size: 11)).foregroundStyle(PilotStyle.muted)
                .padding(.horizontal, 18).frame(height: 40).background(PilotStyle.sidebar.opacity(0.68))
        }.onReceive(NotificationCenter.default.publisher(for: .showShortcutConflicts)) { _ in section = .shortcuts }
    }

    private func heading(_ title: String) -> some View {
        Text(title).font(.system(size: 11, weight: .medium)).foregroundStyle(PilotStyle.muted)
            .padding(.top, 8).padding(.bottom, 3)
    }

    @ViewBuilder private var shortcuts: some View {
        heading("全局快捷键")
        setting("呼出搜索面板", icon: "magnifyingglass") {
            ShortcutRecorder(binding: model.launcher, onRecording: { model.pauseHotKeys($0) },
                             onChange: { model.updateLauncher($0) })
                .fixedSize().padding(.horizontal, 8).frame(minWidth: 52, minHeight: 24)
                .modifier(ControlSurface())
        }
        setting("数字直达 1–9", icon: "number") {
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
                .help("选择数字快捷键的修饰键")
                .accessibilityLabel("数字直达修饰键").accessibilityValue(KeyBinding.modifierLabel(model.directModifiers))
        }
        ForEach(model.shortcutProblems, id: \.self) { issue in
            Label(issue, systemImage: "exclamationmark.triangle").font(.callout).foregroundStyle(.orange)
        }
        Divider().padding(.vertical, 5)
        heading("搜索面板内")
        shortcut("选择 Profile", "↑↓")
        shortcut("切换到所选 Profile", "↵")
        shortcut("添加 Profile", "⌘N")
        shortcut("打开 Chrome Profile 管理器", "⌘P")
        shortcut("关闭面板", "esc")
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
        heading("前 9 个 Profile 可用数字快捷键直达")
        if let error = model.catalogError { Text(error).font(.callout) }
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
                    IconControl(symbol: "chevron.up", label: "向上移动 \(profile.name)") { model.move(profile, by: -1) }
                        .disabled(index == 0)
                    IconControl(symbol: "chevron.down", label: "向下移动 \(profile.name)") { model.move(profile, by: 1) }
                        .disabled(index == model.profiles.count - 1)
                }
            }.frame(height: 41)
        }
    }

    @ViewBuilder private var general: some View {
        heading("软件更新")
        setting("GitHub Releases", icon: "arrow.down.circle") {
            Button(updates.availableVersion.map { "查看更新 · " + $0 } ?? "检查更新…") { updates.check() }
                .buttonStyle(.plain).padding(.horizontal, 8).frame(height: 24).modifier(ControlSurface())
                .disabled(!updates.canCheck)
        }
        setting("每天自动检查更新", icon: "clock") {
            Toggle("每天自动检查更新", isOn: Binding(get: { updates.automaticChecks }, set: updates.setAutomaticChecks))
                .toggleStyle(.switch).labelsHidden().controlSize(.small)
        }
        Divider().padding(.vertical, 5)
        heading("菜单栏")
        setting("登录时启动", icon: "power") {
            Toggle("登录时启动 Chrome Profile Pilot", isOn: Binding(get: { loginEnabled }, set: setLoginEnabled))
                .toggleStyle(.switch).labelsHidden().controlSize(.small)
        }
        if let loginError { Text(loginError).font(.callout).foregroundStyle(.red) }
        Divider().padding(.vertical, 5)
        heading("切换已有 Chrome 窗口")
        setting("辅助功能", icon: "hand.raised") {
            if model.trusted {
                Label("已开启", systemImage: "checkmark").foregroundStyle(PilotStyle.muted)
            } else {
                PermissionSettingsButton(action: model.permission)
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
