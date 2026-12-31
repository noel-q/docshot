import AppKit
@preconcurrency import Carbon

/// What the keys on the person's own keyboard type. Uses their Latin layout, so shortcuts work
/// while they are typing in another alphabet.
@MainActor
public enum KeyLayout {
    /// What a key types with nothing held down.
    public static func character(for keyCode: UInt16) -> String? {
        withLayout { translate(keyCode, $0) } ?? nil
    }

    /// The key that types a character, or that has a name such as `space`.
    public static func keyCode(for chord: KeyChord) -> UInt32? {
        if let fixed = chord.fixedKeyCode { return UInt32(fixed) }
        let found = withLayout { layout in (UInt16(0)..<128).first { translate($0, layout) == chord.key } }
        return (found ?? nil).map { UInt32($0) }
    }

    /// The shortcut a key press makes.
    public static func chord(of event: NSEvent) -> KeyChord? {
        var held: KeyChord.Modifiers = []
        if event.modifierFlags.contains(.control) { held.insert(.control) }
        if event.modifierFlags.contains(.option) { held.insert(.option) }
        if event.modifierFlags.contains(.shift) { held.insert(.shift) }
        if event.modifierFlags.contains(.command) { held.insert(.command) }
        return KeyChord(
            keyCode: event.keyCode, character: character(for: event.keyCode) ?? event.charactersIgnoringModifiers, modifiers: held
        )
    }

    private static func withLayout<Result>(_ body: (UnsafePointer<UCKeyboardLayout>) -> Result) -> Result? {
        guard let source = TISCopyCurrentASCIICapableKeyboardLayoutInputSource()?.takeRetainedValue(),
              let property = TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData) else { return nil }
        let data = Unmanaged<CFData>.fromOpaque(property).takeUnretainedValue()
        guard let bytes = CFDataGetBytePtr(data) else { return nil }
        return withExtendedLifetime(source) {
            body(UnsafeRawPointer(bytes).assumingMemoryBound(to: UCKeyboardLayout.self))
        }
    }

    private static func translate(_ keyCode: UInt16, _ layout: UnsafePointer<UCKeyboardLayout>) -> String? {
        var deadKeys: UInt32 = 0, length = 0
        var characters = [UniChar](repeating: 0, count: 4)
        let status = UCKeyTranslate(
            layout, keyCode, UInt16(kUCKeyActionDisplay), 0, UInt32(LMGetKbdType()),
            OptionBits(kUCKeyTranslateNoDeadKeysMask), &deadKeys, characters.count, &length, &characters
        )
        guard status == noErr, length > 0 else { return nil }
        return String(utf16CodeUnits: characters, count: length).lowercased()
    }

    /// Whether macOS has the shortcut switched on for itself, in System Settings › Keyboard.
    public static func isUsedByMacOS(_ chord: KeyChord) -> Bool {
        guard let keyCode = keyCode(for: chord) else { return false }
        var list: Unmanaged<CFArray>?
        guard CopySymbolicHotKeys(&list) == noErr,
              let shortcuts = list?.takeRetainedValue() as? [[String: Any]] else { return false }
        let wanted = ShortcutBinding(chord: chord, keyCode: keyCode)
        return shortcuts.contains { shortcut in
            shortcut[kHISymbolicHotKeyEnabled as String] as? Bool == true
                && shortcut[kHISymbolicHotKeyCode as String] as? Int == Int(wanted.keyCode)
                && shortcut[kHISymbolicHotKeyModifiers as String] as? Int == Int(wanted.modifiers)
        }
    }
}
