import AppKit
import ProfileCore

extension NSMenuItem {
    static func profileShortcutHint(modifiers: UInt32) -> NSMenuItem {
        let title = L10n.text("Press %@ + a number to switch", KeyBinding.modifierLabel(modifiers))
        if #available(macOS 14, *) { return .sectionHeader(title: title) }
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        item.isEnabled = false
        return item
    }

    static func profile(_ profile: ChromeProfile, slot: Int?, action: Selector) -> NSMenuItem {
        let item = NSMenuItem(title: profile.name, action: action, keyEquivalent: "")
        item.representedObject = profile.id
        if let slot {
            if #available(macOS 14, *) {
                item.badge = NSMenuItemBadge(string: String(slot))
            } else {
                item.title = "\(slot)   \(profile.name)"
            }
        }
        return item
    }
}
