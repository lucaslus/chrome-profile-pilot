import ProfileCore
import AppKit
import SwiftUI

struct ShortcutRecorder: NSViewRepresentable {
    var binding: KeyBinding
    var onRecording: (Bool) -> Void
    var onChange: (KeyBinding) -> Void
    func makeNSView(context: Context) -> RecorderButton {
        let button = RecorderButton()
        button.onChange = onChange
        button.onRecording = onRecording
        button.isBordered = false
        button.font = .systemFont(ofSize: 12, weight: .medium)
        button.toolTip = L10n.text("Record search shortcut")
        button.setAccessibilityLabel(L10n.text("Record search shortcut"))
        button.target = button
        button.action = #selector(RecorderButton.beginRecording)
        return button
    }
    func updateNSView(_ button: RecorderButton, context: Context) {
        button.onChange = onChange
        button.onRecording = onRecording
        if !button.recording { button.title = binding.label }
        button.setAccessibilityValue(button.title)
        button.savedTitle = binding.label
    }
}

final class RecorderButton: NSButton {
    var recording = false
    var savedTitle = ""
    var onChange: ((KeyBinding) -> Void)?
    var onRecording: ((Bool) -> Void)?
    override var acceptsFirstResponder: Bool { true }
    @objc func beginRecording() {
        recording = true
        onRecording?(true)
        title = L10n.text("Press shortcut · Esc to cancel")
        setAccessibilityValue(title)
        window?.makeFirstResponder(self)
    }
    override func keyDown(with event: NSEvent) {
        guard recording else { super.keyDown(with: event); return }
        if event.keyCode == 53 { cancel(); return }
        guard let binding = KeyBinding.from(event) else { NSSound.beep(); return }
        recording = false
        title = binding.label
        onChange?(binding)
        onRecording?(false)
        window?.makeFirstResponder(nil)
    }
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        guard recording else { return super.performKeyEquivalent(with: event) }
        keyDown(with: event)
        return true
    }
    override func resignFirstResponder() -> Bool { cancel(); return super.resignFirstResponder() }
    private func cancel() {
        let wasRecording = recording
        recording = false
        title = savedTitle
        if wasRecording { onRecording?(false) }
    }
}
