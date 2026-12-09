import AppKit
import SwiftUI
import ProfileCore

enum PilotStyle {
    static let ink = adaptive(light: 0x2E3033, dark: 0xF1F1F3)
    static let muted = adaptive(light: 0x62646A, dark: 0xB0B1B6)
    static let border = adaptive(light: 0x000000, dark: 0xFFFFFF).opacity(0.12)
    static let page = adaptive(light: 0xF8F8F9, dark: 0x232426)
    static let surface = adaptive(light: 0xFFFFFF, dark: 0x292A2D)
    static let sidebar = adaptive(light: 0xEFEFF0, dark: 0x202123)
    static let selected = adaptive(light: 0xE4E5E8, dark: 0x3B3C40)
    static let warningBackground = adaptive(light: 0xFFF3DC, dark: 0x383126)
    static let warningAccent = adaptive(light: 0x905A0B, dark: 0xF1BF72)
    static let key = adaptive(light: 0xEDEDF0, dark: 0x323336)

    private static func adaptive(light: Int, dark: Int) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            let rgb = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? dark : light
            return NSColor(srgbRed: CGFloat(rgb >> 16) / 255,
                           green: CGFloat((rgb >> 8) & 255) / 255,
                           blue: CGFloat(rgb & 255) / 255, alpha: 1)
        })
    }
}

private struct PaletteMaterial: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = .popover
        view.blendingMode = .behindWindow
        view.state = .active
        return view
    }
    func updateNSView(_ view: NSVisualEffectView, context: Context) {}
}

struct PaletteBackground: View {
    @Environment(\.accessibilityReduceTransparency) private var solid
    var body: some View {
        ZStack {
            if !solid { PaletteMaterial().accessibilityHidden(true) }
            PilotStyle.page.opacity(solid ? 1 : 0.88)
        }
    }
}

struct KeyCap: View {
    let text: String
    var highlighted = false

    var body: some View {
        Text(verbatim: text)
            .font(.system(size: 11, weight: .medium, design: .default)).monospacedDigit()
            .fixedSize().padding(.horizontal, 5).frame(minWidth: 19, minHeight: 18)
            .foregroundStyle(highlighted ? PilotStyle.ink : PilotStyle.muted)
            .background(highlighted ? PilotStyle.surface : PilotStyle.key, in: RoundedRectangle(cornerRadius: 4))
            .overlay { RoundedRectangle(cornerRadius: 4).strokeBorder(PilotStyle.border, lineWidth: 0.5) }
    }
}

struct ProfileAvatar: View {
    let profile: ChromeProfile
    let image: NSImage?
    let size: CGFloat

    // A directory keeps its color when the user reorders profiles or filters the list.
    private var tint: Color {
        let colors: [Color] = [.indigo, .teal, .purple, .pink, .blue, .brown]
        let index = profile.id.utf8.reduce(0) { ($0 * 31 + Int($1)) % colors.count }
        return colors[index]
    }

    var body: some View {
        ZStack {
            if let image {
                Image(nsImage: image).resizable().scaledToFill()
            } else {
                Circle().fill(tint.opacity(0.18))
                Text(String(profile.name.prefix(1)).uppercased())
                    .font(.system(size: size * 0.43, weight: .semibold, design: .rounded))
            }
        }.frame(width: size, height: size).clipShape(Circle())
            .overlay { Circle().strokeBorder(PilotStyle.border, lineWidth: 0.65) }
            .accessibilityHidden(true)
    }
}

extension ChromeProfile {
    var displayDetail: String {
        let localSuffix = " (\(name))"
        if menuName.hasSuffix(localSuffix), menuName.count > localSuffix.count {
            return String(menuName.dropLast(localSuffix.count))
        }
        if menuName.caseInsensitiveCompare(name) != .orderedSame { return menuName }
        if directory.hasPrefix("ProfileHop-"), let id = UUID(uuidString: String(directory.dropFirst(11))) {
            return L10n.text("Local profile · %@", id.uuidString.prefix(8).lowercased())
        }
        return directory
    }
}

struct IconControl: View {
    let symbol: String
    let label: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 13, weight: .medium))
                .frame(width: 28, height: 26).contentShape(Rectangle())
        }.buttonStyle(.borderless).accessibilityLabel(label).help(label)
    }
}

struct PermissionSettingsButton: View {
    var title: String = L10n.text("Open Settings")
    var accessibilityLabel: String = PrivacySettings.accessibilitySettingsLabel()
    var helpText: String? = nil
    var showShortcut = false
    let action: () -> Void

    private var resolvedHelp: String {
        if let helpText { return helpText }
        return showShortcut ? PrivacySettings.accessibilitySettingsLabel(showShortcut: true) : accessibilityLabel
    }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 7) {
                Text(title).font(.system(size: 12, weight: .semibold))
                if showShortcut {
                    Text(verbatim: "⌘O").font(.system(size: 11, weight: .medium))
                        .opacity(0.75).accessibilityHidden(true)
                } else {
                    Image(systemName: "arrow.up.right").font(.system(size: 10, weight: .semibold))
                        .accessibilityHidden(true)
                }
            }
        }.buttonStyle(PermissionButtonStyle()).fixedSize()
            .accessibilityLabel(accessibilityLabel)
            .help(resolvedHelp)
    }

    private struct PermissionButtonStyle: ButtonStyle {
        @State private var hovered = false
        func makeBody(configuration: Configuration) -> some View {
            configuration.label.padding(.horizontal, 10).frame(height: 28)
                .foregroundStyle(PilotStyle.page)
                .background(PilotStyle.ink.opacity(configuration.isPressed ? 0.72 : (hovered ? 1 : 0.9)),
                            in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                .contentShape(Rectangle()).onHover { hovered = $0 }
        }
    }
}

struct PermissionStatusBadge: View {
    var body: some View {
        HStack(spacing: 5) {
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(.green)
                .accessibilityHidden(true)
            Text(L10n.text("Enabled"))
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(PilotStyle.muted)
        }
    }
}
