import ProfileCore
import AppKit
import SwiftUI

/// The field editor owns the placeholder and marked text throughout IME composition.
struct ProfileSearchField: NSViewRepresentable {
    @Binding var query: String

    func makeCoordinator() -> Coordinator { Coordinator(query: $query) }

    func makeNSView(context: Context) -> NSTextField {
        let field = SearchTextField()
        field.delegate = context.coordinator
        field.font = .systemFont(ofSize: 18)
        field.textColor = .labelColor
        field.focusRingType = .none
        field.isBezeled = false
        field.drawsBackground = false
        field.usesSingleLineMode = true
        field.lineBreakMode = .byClipping
        field.placeholderAttributedString = NSAttributedString(
            string: L10n.text("Search profiles…"), attributes: [.foregroundColor: NSColor.secondaryLabelColor])
        field.setAccessibilityLabel(L10n.text("Search profiles"))
        field.setAccessibilityHelp(L10n.text("Search by name or folder"))
        field.setContentHuggingPriority(.defaultLow, for: .horizontal)
        field.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        return field
    }

    func updateNSView(_ field: NSTextField, context: Context) {
        context.coordinator.query = $query
        guard (field.currentEditor() as? NSTextView)?.hasMarkedText() != true else { return }
        if field.stringValue != query { field.stringValue = query }
    }

    final class Coordinator: NSObject, NSTextFieldDelegate {
        var query: Binding<String>
        init(query: Binding<String>) { self.query = query }

        func controlTextDidChange(_ notification: Notification) {
            guard let field = notification.object as? NSTextField,
                  (field.currentEditor() as? NSTextView)?.hasMarkedText() != true else { return }
            query.wrappedValue = field.stringValue
        }
    }

    private final class SearchTextField: NSTextField {
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            NotificationCenter.default.removeObserver(self, name: .focusProfileSearch, object: nil)
            guard let window else { return }
            window.initialFirstResponder = self
            DispatchQueue.main.async { [weak self] in self?.focusSearch() }
            NotificationCenter.default.addObserver(self, selector: #selector(focusSearch),
                                                   name: .focusProfileSearch, object: nil)
        }
        @objc private func focusSearch() {
            guard let window, window.isKeyWindow, currentEditor() == nil else { return }
            window.makeFirstResponder(self)
        }
    }
}
