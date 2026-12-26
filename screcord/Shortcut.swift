import Carbon.HIToolbox
import AppKit

struct Shortcut: Codable, Equatable {
    let key: UInt32
    let modifiers: UInt32
    let character: String

    static let standard = Shortcut(key: UInt32(kVK_ANSI_R), modifiers: UInt32(controlKey | cmdKey), character: "R")

    var label: String {
        let symbols = [(controlKey, "⌃"), (optionKey, "⌥"), (shiftKey, "⇧"), (cmdKey, "⌘")]
        return symbols.compactMap { modifiers & UInt32($0.0) == 0 ? nil : $0.1 }.joined() + character
    }

    static func from(_ event: NSEvent) -> Self? {
        let flags = event.modifierFlags
        guard !flags.intersection([.command, .control, .option]).isEmpty,
              let text = event.characters(byApplyingModifiers: [])?.uppercased(),
              text.count == 1, text.first?.isLetter == true || text.first?.isNumber == true else { return nil }
        var modifiers = 0
        if flags.contains(.control) { modifiers |= controlKey }
        if flags.contains(.option) { modifiers |= optionKey }
        if flags.contains(.shift) { modifiers |= shiftKey }
        if flags.contains(.command) { modifiers |= cmdKey }
        return Shortcut(key: UInt32(event.keyCode), modifiers: UInt32(modifiers), character: text)
    }
}

/// Register only the specific keys used by the recorder, without changing app focus.
@MainActor
final class GlobalShortcut {
    enum PickerKey: UInt32, CaseIterable {
        case cancel = 53, confirm = 36, fullScreen = 49
    }

    private static let signature: OSType = 0x53435243
    private var pickerKeys: [EventHotKeyRef] = []
    private var pickerAction: ((PickerKey) -> Void)?
    private(set) var isShared = false
    private var registered: Shortcut?
    private var hotKey: EventHotKeyRef?
    private var handler: EventHandlerRef?
    private let perform: () -> Void

    init(perform: @escaping () -> Void) {
        self.perform = perform
        var event = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, event, context in
            guard let context, let event else { return OSStatus(eventNotHandledErr) }
            let shortcut = Unmanaged<GlobalShortcut>.fromOpaque(context).takeUnretainedValue()
            return MainActor.assumeIsolated { shortcut.handle(event) }
        }, 1, &event, Unmanaged.passUnretained(self).toOpaque(), &handler)
    }

    private func handle(_ event: EventRef) -> OSStatus {
        var id = EventHotKeyID()
        let status = GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                                       nil, MemoryLayout<EventHotKeyID>.size, nil, &id)
        guard status == noErr, id.signature == Self.signature else { return OSStatus(eventNotHandledErr) }
        if id.id == 0 { perform() }
        else if let key = PickerKey(rawValue: id.id) { pickerAction?(key) }
        return noErr
    }

    // The overlay never becomes key. Reserve Esc, Return and Space only while it is visible.
    func beginPicking(_ action: @escaping (PickerKey) -> Void) {
        endPicking()
        pickerAction = action
        for key in PickerKey.allCases {
            let id = EventHotKeyID(signature: Self.signature, id: key.rawValue)
            var ref: EventHotKeyRef?
            let status = RegisterEventHotKey(key.rawValue, 0, id, GetApplicationEventTarget(),
                                             OptionBits(kEventHotKeyExclusive), &ref)
            if status == noErr, let ref { pickerKeys.append(ref) }
        }
    }

    func endPicking() {
        pickerKeys.forEach { UnregisterEventHotKey($0) }
        pickerKeys.removeAll()
        pickerAction = nil
    }

    /// Keep the previous binding active if the new one is taken.
    func register(_ shortcut: Shortcut) -> Bool {
        if shortcut == registered { return true }
        guard handler != nil else { return false }
        var replacement: EventHotKeyRef?
        let id = EventHotKeyID(signature: Self.signature, id: 0)
        func install(_ flags: OptionBits) -> OSStatus {
            RegisterEventHotKey(shortcut.key, shortcut.modifiers, id, GetApplicationEventTarget(), flags, &replacement)
        }
        let status = install(OptionBits(kEventHotKeyExclusive))
        if status != noErr {
            guard status == eventHotKeyExistsErr, install(0) == noErr else { return false }
        }
        isShared = status != noErr
        registered = shortcut
        if let hotKey { UnregisterEventHotKey(hotKey) }
        hotKey = replacement
        return true
    }

    deinit {
        pickerKeys.forEach { UnregisterEventHotKey($0) }
        if let hotKey { UnregisterEventHotKey(hotKey) }
        if let handler { RemoveEventHandler(handler) }
    }
}
