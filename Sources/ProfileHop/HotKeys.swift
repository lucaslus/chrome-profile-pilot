import AppKit
import Carbon
import ProfileCore

struct KeyBinding: Codable, Equatable {
    var keyCode: UInt32
    var modifiers: UInt32

    static let launcher = KeyBinding(keyCode: UInt32(kVK_ANSI_P), modifiers: UInt32(controlKey | optionKey))
    static let digitCodes: [UInt32] = [18, 19, 20, 21, 23, 22, 26, 28, 25]
    static let names: [UInt32: String] = [0:"A",1:"S",2:"D",3:"F",4:"H",5:"G",6:"Z",7:"X",8:"C",9:"V",11:"B",12:"Q",13:"W",14:"E",15:"R",16:"Y",17:"T",18:"1",19:"2",20:"3",21:"4",22:"6",23:"5",24:"=",25:"9",26:"7",27:"−",28:"8",29:"0",30:"]",31:"O",32:"U",33:"[",34:"I",35:"P",37:"L",38:"J",39:"'",40:"K",41:";",42:"\\",43:",",44:"/",45:"N",46:"M",47:".",UInt32(kVK_Space):L10n.text("Space"),50:"`",96:"F5",97:"F6",98:"F7",99:"F3",100:"F8",101:"F9",103:"F11",109:"F10",111:"F12",118:"F4",120:"F2",122:"F1"]

    var label: String {
        let key = Self.names[keyCode] ?? L10n.text("Key %@", String(keyCode))
        return Self.modifierLabel(modifiers) + key
    }

    static func modifierLabel(_ value: UInt32) -> String {
        (value & UInt32(controlKey) != 0 ? "⌃" : "") +
        (value & UInt32(optionKey) != 0 ? "⌥" : "") +
        (value & UInt32(shiftKey) != 0 ? "⇧" : "") +
        (value & UInt32(cmdKey) != 0 ? "⌘" : "")
    }
    static func from(_ event: NSEvent) -> KeyBinding? {
        var value: UInt32 = 0
        if event.modifierFlags.contains(.control) { value |= UInt32(controlKey) }
        if event.modifierFlags.contains(.option) { value |= UInt32(optionKey) }
        if event.modifierFlags.contains(.command) { value |= UInt32(cmdKey) }
        if event.modifierFlags.contains(.shift) { value |= UInt32(shiftKey) }
        // Plain/Shift-only keys must remain available for normal typing.
        guard value & UInt32(controlKey | optionKey | cmdKey) != 0,
              names[UInt32(event.keyCode)] != nil else { return nil }
        return KeyBinding(keyCode: UInt32(event.keyCode), modifiers: value)
    }
}

final class HotKeyManager {
    private var handler: EventHandlerRef?
    private var refs: [EventHotKeyRef] = []
    private var actions: [UInt32: () -> Void] = [:]

    init() {
        var spec = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, event, context in
            guard let event, let context else { return OSStatus(eventNotHandledErr) }
            var identifier = EventHotKeyID()
            let status = GetEventParameter(event, EventParamName(kEventParamDirectObject),
                EventParamType(typeEventHotKeyID), nil, MemoryLayout<EventHotKeyID>.size, nil, &identifier)
            guard status == noErr else { return status }
            let manager = Unmanaged<HotKeyManager>.fromOpaque(context).takeUnretainedValue()
            manager.actions[identifier.id]?()
            return noErr
        }, 1, &spec, Unmanaged.passUnretained(self).toOpaque(), &handler)
    }

    func clear() {
        refs.forEach { UnregisterEventHotKey($0) }
        refs.removeAll()
        actions.removeAll()
    }

    func register(_ binding: KeyBinding, id: UInt32, action: @escaping () -> Void) -> Bool {
        var ref: EventHotKeyRef?
        let status = RegisterEventHotKey(binding.keyCode, binding.modifiers,
            EventHotKeyID(signature: 0x50484F50, id: id), GetApplicationEventTarget(),
            OptionBits(kEventHotKeyExclusive), &ref)
        guard status == noErr, let ref else { return false }
        refs.append(ref)
        actions[id] = action
        return true
    }

    deinit {
        clear()
        if let handler { RemoveEventHandler(handler) }
    }
}
