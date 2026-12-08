import AppKit
import SwiftUI
import XCTest
import ProfileCore
@testable import ProfileHop

final class ProfileSearchFieldTests: XCTestCase {
    @MainActor
    func testComposingAndCommittingSearchWithFieldEditor() throws {
        _ = NSApplication.shared
        var query = ""
        let binding = Binding<String>(get: { query }, set: { query = $0 })
        let host = NSHostingView(rootView: ProfileSearchField(query: binding).frame(width: 240, height: 28))
        let window = NSWindow(contentRect: NSRect(origin: .zero, size: host.fittingSize),
                              styleMask: [.titled], backing: .buffered, defer: false)
        window.contentView = host
        host.layoutSubtreeIfNeeded()
        func textField(in view: NSView) -> NSTextField? {
            if let field = view as? NSTextField { return field }
            return view.subviews.compactMap { textField(in: $0) }.first
        }
        let field = try XCTUnwrap(textField(in: host))
        XCTAssertEqual(field.placeholderAttributedString?.string, L10n.text("Search profiles…"))
        XCTAssertTrue(window.makeFirstResponder(field))
        let editor = try XCTUnwrap(field.currentEditor() as? NSTextView)
        editor.setMarkedText("muse", selectedRange: NSRange(location: 4, length: 0),
                             replacementRange: NSRange(location: NSNotFound, length: 0))
        XCTAssertTrue((window.firstResponder as? NSTextInputClient)?.hasMarkedText() == true)
        XCTAssertEqual(editor.string, "muse")
        XCTAssertEqual(query, "")
        editor.insertText("暮色", replacementRange: editor.markedRange())
        XCTAssertFalse(editor.hasMarkedText())
        XCTAssertEqual(query, "暮色")
    }
}
