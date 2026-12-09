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
            } else if model.showingPermissions {
                PermissionsView(model: model)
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
                        IconControl(symbol: "xmark", label: L10n.text("Dismiss")) { model.message = nil }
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
                IconControl(symbol: "xmark.circle", label: L10n.text("Clear search")) { clearSearch() }
            }
            IconControl(symbol: "slider.horizontal.3", label: L10n.text("Settings")) { model.showSettings?() }
                .foregroundStyle(PilotStyle.muted)
        }.padding(.leading, 20).padding(.trailing, 12).frame(height: 59)
    }

    private var sectionHeading: some View {
        HStack(spacing: 7) {
            Text(searching ? L10n.text("Results") : L10n.text("Profiles")).fontWeight(.medium)
            Text(verbatim: "\(model.filtered.count)").monospacedDigit()
            Spacer()
        }.font(.system(size: 11)).foregroundStyle(PilotStyle.muted)
            .padding(.horizontal, 19).frame(height: 32)
    }

    private var permissionBar: some View {
        HStack(spacing: 8) {
            Image(systemName: "exclamationmark.triangle").foregroundStyle(PilotStyle.warningAccent)
                .accessibilityHidden(true)
            Text(permissionBarMessage)
                .font(.system(size: 12)).foregroundStyle(PilotStyle.ink)
                .lineLimit(1).truncationMode(.tail)
            Spacer(minLength: 4)
            PermissionSettingsButton(showShortcut: true, action: model.permission)
        }.padding(.leading, 19).padding(.trailing, 14).frame(height: 44)
            .background(PilotStyle.warningBackground)
    }

    private var permissionBarMessage: String {
        if PrivacySettings.usesModernDeviceControlLabel {
            return model.permissionTarget.map { L10n.text("Enable Device Control and Data Access to switch to %@.", $0) }
                ?? L10n.text("Enable Device Control and Data Access to switch windows.")
        }
        return model.permissionTarget.map { L10n.text("Enable Accessibility to switch to %@.", $0) }
            ?? L10n.text("Enable Accessibility to switch windows.")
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
                        Text(searching ? L10n.text("No matches") : L10n.text("No profiles found")).font(.headline)
                        Button(searching ? L10n.text("Clear search") : L10n.text("Reload")) {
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
            .accessibilityLabel(L10n.text("Switch to %@, %@ %@", profile.name, profile.displayDetail, shortcut))
            .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private var actions: some View {
        HStack(spacing: 8) {
            Button { model.addProfile() } label: {
                HStack(spacing: 6) {
                    Image(systemName: "person.badge.plus")
                    Text(L10n.text("Add"))
                    KeyCap(text: "⌘N")
                }
            }.buttonStyle(PaletteActionStyle()).disabled(model.isSwitching)
                .accessibilityLabel(L10n.text("Add a profile and sign in"))
                .help(L10n.text("Create a profile and sign in to Google"))
            Button { model.openProfilePicker() } label: {
                HStack(spacing: 6) {
                    Image(systemName: "person.2")
                    Text(L10n.text("Manage"))
                    KeyCap(text: "⌘P")
                }
            }.buttonStyle(PaletteActionStyle()).disabled(model.isSwitching)
                .accessibilityLabel(L10n.text("Manage profiles")).help(L10n.text("Open the Chrome profile picker (⌘P)"))
            Spacer()
            if model.isSwitching { ProgressView().controlSize(.small) }
            Image(systemName: "arrow.up.arrow.down").accessibilityHidden(true)
            Text(L10n.text("Select"))
            Divider().frame(height: 14).padding(.horizontal, 3)
            Button { model.chooseSelected() } label: {
                HStack(spacing: 7) {
                    Text(L10n.text("Switch")).fontWeight(.semibold)
                    KeyCap(text: "↵", highlighted: true)
                }
            }.buttonStyle(PaletteActionStyle()).foregroundStyle(PilotStyle.ink)
                .disabled(model.filtered.isEmpty || model.isSwitching)
                .accessibilityLabel(L10n.text("Switch to selected profile"))
        }.font(.system(size: 12)).foregroundStyle(PilotStyle.muted)
            .padding(.horizontal, 11).frame(height: 40)
            .background(PilotStyle.sidebar.opacity(0.68))
    }

    private func clearSearch() {
        model.query = ""
        NotificationCenter.default.post(name: .focusProfileSearch, object: nil)
    }
}

struct PermissionsView: View {
    @ObservedObject var model: AppModel

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 9) {
                Image(systemName: "lock.shield").font(.system(size: 16, weight: .medium))
                    .foregroundStyle(PilotStyle.muted).accessibilityHidden(true)
                Text(L10n.text("Permissions")).font(.system(size: 18, weight: .medium))
                Spacer()
                IconControl(symbol: "slider.horizontal.3", label: L10n.text("Settings")) { model.showSettings?() }
                    .foregroundStyle(PilotStyle.muted)
                IconControl(symbol: "xmark", label: L10n.text("Close panel")) { model.hidePanel?() }
                    .foregroundStyle(PilotStyle.muted)
            }.padding(.leading, 19).padding(.trailing, 12).frame(height: 59)
            Divider()
            VStack(spacing: 16) {
                Text(model.isTranslocated
                     ? L10n.text("Move Chrome Profile Pilot to Applications before granting permissions.")
                     : L10n.text("Allow access to read and switch Chrome profiles."))
                    .font(.callout).foregroundStyle(PilotStyle.muted)
                    .multilineTextAlignment(.center)
                VStack(spacing: 0) {
                    permissionRow(
                        title: L10n.text("Chrome data"),
                        detail: L10n.text("Allow Google Chrome in Files & Folders"),
                        granted: !model.fileAccessDenied,
                        buttonLabel: L10n.text("Open Files & Folders settings"),
                        action: model.openFilesAndFoldersSettings
                    )
                    Divider().padding(.leading, 48)
                    permissionRow(
                        title: PrivacySettings.accessibilityTitle,
                        detail: L10n.text("Switch Chrome windows"),
                        granted: model.trusted,
                        buttonLabel: PrivacySettings.accessibilitySettingsLabel(),
                        action: model.permission
                    )
                }
                .frame(width: 460)
                .background(PilotStyle.surface, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .strokeBorder(PilotStyle.border, lineWidth: 1).allowsHitTesting(false)
                }
            }.padding(.horizontal, 24).frame(maxWidth: .infinity, maxHeight: .infinity)
            Divider()
            HStack(spacing: 8) {
                Text(L10n.text("%@ of 2 enabled", String(model.grantedPermissionCount))).monospacedDigit()
                Spacer()
                if !model.fileAccessDenied {
                    Button(L10n.text("Continue")) { model.finishPermissionSetup() }
                        .buttonStyle(.plain).foregroundStyle(PilotStyle.ink).fontWeight(.medium)
                } else {
                    Button { model.hidePanel?() } label: {
                        HStack(spacing: 6) { Text(L10n.text("Close")); KeyCap(text: "esc") }
                    }.buttonStyle(.plain)
                }
            }.font(.system(size: 11)).foregroundStyle(PilotStyle.muted)
                .padding(.horizontal, 18).frame(height: 40).background(PilotStyle.sidebar.opacity(0.68))
        }.frame(height: 437)
    }

    private func permissionRow(title: String, detail: String, granted: Bool,
                               buttonLabel: String, action: @escaping () -> Void) -> some View {
        HStack(spacing: 12) {
            Image(systemName: granted ? "checkmark.circle.fill" : "circle")
                .font(.system(size: 17, weight: .medium))
                .foregroundStyle(granted ? Color.green : PilotStyle.muted.opacity(0.55))
                .frame(width: 20)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: 13.5, weight: .medium)).foregroundStyle(PilotStyle.ink)
                Text(detail).font(.system(size: 11.5)).foregroundStyle(PilotStyle.muted).lineLimit(1)
            }
            Spacer(minLength: 10)
            if granted {
                Text(L10n.text("Enabled")).font(.system(size: 12, weight: .medium))
                    .foregroundStyle(PilotStyle.muted)
            } else {
                PermissionSettingsButton(accessibilityLabel: buttonLabel, action: action)
            }
        }.padding(.horizontal, 16).frame(height: 60)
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
