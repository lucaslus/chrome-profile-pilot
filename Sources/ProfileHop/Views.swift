import AppKit
import SwiftUI
import ProfileCore

extension Notification.Name {
    static let focusProfileSearch = Notification.Name("focusProfileSearch")
}

struct PilotPanelContents: View {
    @ObservedObject var model: AppModel

    var body: some View {
        Group {
            if model.showingSettings {
                SettingsView(model: model)
            } else {
                SwitcherView(model: model)
            }
        }.frame(width: 584).background(PaletteBackground())
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(PilotStyle.border, lineWidth: 1).allowsHitTesting(false)
            }
    }
}

struct SwitcherView: View {
    @ObservedObject var model: AppModel
    @State private var hoveredID: String?

    private var searching: Bool { !model.query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    var body: some View {
        VStack(spacing: 0) {
            searchBar
            Divider()
            sectionHeading
            results
            if let error = model.message ?? model.catalogError {
                HStack(alignment: .top, spacing: 8) {
                    Image(systemName: "exclamationmark.triangle").foregroundStyle(PilotStyle.warningAccent)
                    Text(error).font(.callout).fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    if model.message != nil {
                        IconControl(symbol: "xmark", label: "关闭提示") { model.message = nil }
                    }
                }.padding(.horizontal, 18).padding(.vertical, 8)
                    .background(PilotStyle.warningBackground)
            }
            if !model.trusted {
                Divider()
                permissionBar
            }
            Divider()
            actions
        }.frame(height: 437)
            .onReceive(NotificationCenter.default.publisher(for: .focusProfileSearch)) { _ in
                hoveredID = nil
            }
    }

    private var searchBar: some View {
        HStack(spacing: 12) {
            Image(systemName: "magnifyingglass").font(.system(size: 19, weight: .regular))
                .foregroundStyle(PilotStyle.muted).accessibilityHidden(true)
            ProfileSearchField(query: $model.query).frame(height: 26)
                .onChange(of: model.query) { _ in model.selectedIndex = 0 }
            if !model.query.isEmpty {
                IconControl(symbol: "xmark.circle", label: "清除搜索") { clearSearch() }
            }
            IconControl(symbol: "slider.horizontal.3", label: "设置快捷键和 Profile 顺序") { model.showSettings?() }
                .foregroundStyle(PilotStyle.muted)
        }.padding(.leading, 20).padding(.trailing, 12).frame(height: 59)
    }

    private var sectionHeading: some View {
        HStack(spacing: 7) {
            Text(searching ? "搜索结果" : "我的 Profile").fontWeight(.medium)
            Text(verbatim: "\(model.filtered.count)").monospacedDigit()
            Spacer()
        }.font(.system(size: 11)).foregroundStyle(PilotStyle.muted)
            .padding(.horizontal, 19).frame(height: 32)
    }

    private var permissionBar: some View {
        HStack(spacing: 8) {
            Image(systemName: "exclamationmark.triangle").foregroundStyle(PilotStyle.warningAccent)
                .accessibilityHidden(true)
            Text(model.permissionTarget.map { "请开启辅助功能以切换到「" + $0 + "」" }
                 ?? "切换已有窗口需要辅助功能权限")
                .font(.system(size: 12)).foregroundStyle(PilotStyle.ink)
                .lineLimit(1).truncationMode(.tail)
            Spacer(minLength: 4)
            PermissionSettingsButton(showShortcut: true, action: model.permission)
        }.padding(.leading, 19).padding(.trailing, 14).frame(height: 44)
            .background(PilotStyle.warningBackground)
    }

    private var results: some View {
        let matches = model.filtered
        return ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 2) {
                    ForEach(Array(matches.enumerated()), id: \.element.id) { index, profile in
                        row(profile, selected: index == model.selectedIndex).id(profile.id)
                    }
                }.padding(.horizontal, 8).padding(.bottom, 6)
            }
            .scrollIndicators(.hidden)
            .overlay {
                if matches.isEmpty {
                    VStack(spacing: 9) {
                        Image(systemName: searching ? "magnifyingglass" : "person.crop.circle")
                            .font(.system(size: 22, weight: .regular)).foregroundStyle(PilotStyle.muted)
                        Text(searching ? "没有匹配的 Profile" : "没有可用的 Chrome Profile").font(.headline)
                        Button(searching ? "清除搜索" : "重新读取") {
                            if searching { clearSearch() } else { model.refresh() }
                        }.controlSize(.small)
                    }
                }
            }
            .onChange(of: model.selectedIndex) { index in
                if matches.indices.contains(index) { proxy.scrollTo(matches[index].id) }
            }
            .onReceive(NotificationCenter.default.publisher(for: .focusProfileSearch)) { _ in
                if matches.indices.contains(model.selectedIndex) { proxy.scrollTo(matches[model.selectedIndex].id) }
            }
        }
        // Reset the scroll position together with the result set.
        .id(model.query)
    }

    private func row(_ profile: ChromeProfile, selected: Bool) -> some View {
        let shortcut = model.slotLabel(profile)
        return Button { model.chooseID(profile.id) } label: {
            HStack(spacing: 10) {
                ProfileAvatar(profile: profile, image: model.avatars[profile.id], size: 27)
                Text(verbatim: profile.name).font(.system(size: 14, weight: selected ? .semibold : .medium))
                    .lineLimit(1).truncationMode(.tail).layoutPriority(1)
                Text(verbatim: profile.displayDetail).font(.system(size: 12))
                    .lineLimit(1).truncationMode(.middle).foregroundStyle(PilotStyle.muted)
                Spacer(minLength: 5)
                if !shortcut.isEmpty {
                    Text(verbatim: shortcut).font(.system(size: 12)).monospacedDigit()
                        .foregroundStyle(selected ? PilotStyle.ink : PilotStyle.muted).fixedSize()
                }
            }.padding(.horizontal, 11).frame(height: 41)
                .background(selected ? PilotStyle.selected : (hoveredID == profile.id ? PilotStyle.key : .clear),
                            in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                .contentShape(Rectangle())
        }.buttonStyle(.plain)
            .onHover { inside in
                if inside { hoveredID = profile.id } else if hoveredID == profile.id { hoveredID = nil }
            }
            .help(profile.menuName + " · " + profile.directory)
            .accessibilityLabel("切换到 \(profile.name)，\(profile.displayDetail) \(shortcut)")
            .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private var actions: some View {
        HStack(spacing: 8) {
            Button { model.addProfile() } label: {
                HStack(spacing: 6) {
                    Image(systemName: "person.badge.plus")
                    Text("添加 Profile")
                    KeyCap(text: "⌘N")
                }
            }.buttonStyle(PaletteActionStyle()).disabled(model.isSwitching)
                .accessibilityLabel("添加 Profile 并登录新账号")
                .help("创建独立的 Chrome Profile 并打开 Google 账号登录页")
            Button { model.openProfilePicker() } label: {
                HStack(spacing: 6) {
                    Image(systemName: "person.2")
                    Text("管理 Profile")
                    KeyCap(text: "⌘P")
                }
            }.buttonStyle(PaletteActionStyle()).disabled(model.isSwitching)
                .accessibilityLabel("管理 Profile").help("在 Chrome 中打开 Profile 管理器（⌘P）")
            Spacer()
            if model.isSwitching { ProgressView().controlSize(.small) }
            Image(systemName: "arrow.up.arrow.down").accessibilityHidden(true)
            Text("选择")
            Divider().frame(height: 14).padding(.horizontal, 3)
            Button { model.chooseSelected() } label: {
                HStack(spacing: 7) {
                    Text("切换").fontWeight(.semibold)
                    KeyCap(text: "↵", highlighted: true)
                }
            }.buttonStyle(PaletteActionStyle()).foregroundStyle(PilotStyle.ink)
                .disabled(model.filtered.isEmpty || model.isSwitching)
                .accessibilityLabel("切换到选中的 Profile")
        }.font(.system(size: 12)).foregroundStyle(PilotStyle.muted)
            .padding(.horizontal, 11).frame(height: 40)
            .background(PilotStyle.sidebar.opacity(0.68))
    }

    private func clearSearch() {
        model.query = ""
        NotificationCenter.default.post(name: .focusProfileSearch, object: nil)
    }
}

private struct PaletteActionStyle: ButtonStyle {
    @State private var hovered = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label.padding(.horizontal, 6).frame(height: 27)
            .background(hovered || configuration.isPressed ? PilotStyle.selected : .clear,
                        in: RoundedRectangle(cornerRadius: 5))
            .contentShape(Rectangle()).onHover { hovered = $0 }
    }
}
