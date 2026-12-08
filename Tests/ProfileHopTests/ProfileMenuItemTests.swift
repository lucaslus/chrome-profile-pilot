import AppKit
import Carbon
import ProfileCore
import XCTest
@testable import ProfileHop

final class ProfileMenuItemTests: XCTestCase {
    @MainActor
    func testMenuHintUsesConfiguredModifiers() {
        let hint = NSMenuItem.profileShortcutHint(modifiers: UInt32(shiftKey | cmdKey))
        XCTAssertEqual(hint.title, L10n.text("Press %@ + a number to switch", "⇧⌘"))
        XCTAssertNil(hint.action)
    }

    @MainActor
    func testOnlyAssignedProfilesShowADigit() {
        let profile = ChromeProfile(directory: "Profile 21", name: "Work")
        let select = NSSelectorFromString("selectProfile:")
        let assigned = NSMenuItem.profile(profile, slot: 3, action: select)
        let unassigned = NSMenuItem.profile(profile, slot: nil, action: select)
        for item in [assigned, unassigned] {
            XCTAssertEqual(item.representedObject as? String, profile.id)
            XCTAssertEqual(item.action, select)
            XCTAssertEqual(item.keyEquivalent, "")
        }
        XCTAssertEqual(unassigned.title, "Work")
        if #available(macOS 14, *) {
            XCTAssertEqual(assigned.title, "Work")
            XCTAssertEqual(assigned.badge?.stringValue, "3")
            XCTAssertNil(unassigned.badge)
        } else {
            XCTAssertEqual(assigned.title, "3   Work")
        }
    }
}
