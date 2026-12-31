import Combine
import Foundation

/// The shortcuts in force. Those for the capture screen and the preview cards are saved here;
/// the global ones belong to `HotkeyService`, which also registers them.
@MainActor
public final class KeySettings: ObservableObject {
    public static let shared = KeySettings()
    static let savedKey = "DocShotKeys"

    @Published public private(set) var map: Keymap
    private let defaults: UserDefaults
    private let hotkeys: HotkeyService

    init(defaults: UserDefaults = .standard, hotkeys: HotkeyService = .shared) {
        self.defaults = defaults
        self.hotkeys = hotkeys
        var global: [ShortcutAction: KeyChord] = [:]
        for action in ShortcutAction.allCases where !hotkeys.isCleared(action) {
            let binding = hotkeys.binding(for: action)
            var chord = binding.chord
            // Up to build 7 a shortcut was saved as what it types with Shift, such as & for 7.
            if KeyLayout.keyCode(for: chord) == nil, let typed = KeyLayout.character(for: UInt16(binding.keyCode)) {
                chord = KeyChord(typed, chord.modifiers)
            }
            global[action] = chord
        }
        map = Keymap(saved: defaults.dictionary(forKey: Self.savedKey) ?? [:], global: global)
    }

    /// Sets a shortcut, or removes it with nil. Whatever had the key goes without.
    /// - Parameter keyCode: the key that was pressed, for a global shortcut.
    /// - Returns: why macOS refused a global one; everything is then as it was.
    @discardableResult
    public func set(_ command: KeyCommand, to chord: KeyChord?, keyCode: UInt32? = nil) -> String? {
        apply(map.setting(command, to: chord), pressed: command, keyCode: keyCode)
    }

    @discardableResult
    public func resetAll() -> String? { apply(.defaults) }

    private func apply(_ next: Keymap, pressed: KeyCommand? = nil, keyCode: UInt32? = nil) -> String? {
        // The key that was pressed counts too: on a layout such as Dvorak the usual shortcut can
        // be on another key than the one it was registered with.
        let changed = ShortcutAction.allCases.filter { action in
            next[action.command] != map[action.command]
                || (action.command == pressed && keyCode != nil && hotkeys.binding(for: action).keyCode != keyCode)
        }
        let before = changed.map { (action: $0, binding: hotkeys.isCleared($0) ? nil : hotkeys.binding(for: $0)) }
        // All let go first, so two can swap.
        for action in changed { hotkeys.clear(action) }
        for action in changed {
            guard let chord = next[action.command] else { continue }
            let binding: ShortcutBinding?
            if action.command == pressed, let keyCode {
                binding = ShortcutBinding(chord: chord, keyCode: keyCode)
            } else if chord == action.defaultBinding.chord {
                binding = action.defaultBinding
            } else {
                binding = KeyLayout.keyCode(for: chord).map { ShortcutBinding(chord: chord, keyCode: $0) }
            }
            if let binding, hotkeys.setBinding(binding, for: action) { continue }
            let problem = binding == nil ? "Your keyboard has no \(chord.label)." : hotkeys.lastError
            for (action, _) in before { hotkeys.clear(action) }
            for (action, binding) in before {
                if let binding { hotkeys.restore(binding, for: action) }
            }
            return problem ?? "macOS didn’t accept \(chord.label)."
        }
        let saved = next.saved
        if saved.isEmpty {
            defaults.removeObject(forKey: Self.savedKey)
        } else {
            defaults.set(saved, forKey: Self.savedKey)
        }
        map = next
        return nil
    }

    /// Something outside DocShot that has a shortcut, so it won't work here. macOS only tells of
    /// its own shortcuts and of apps that keep one to themselves, so nothing said is no promise.
    public func conflict(with command: KeyCommand) -> String? {
        guard let chord = map[command] else { return nil }
        if KeyLayout.isUsedByMacOS(chord) {
            return "macOS uses \(chord.label) too. Change one of them: macOS’s are in System Settings, under Keyboard."
        }
        let isTaken: Bool
        switch command.scope {
        case .anywhere: isTaken = command.action.map { hotkeys.failed.contains($0) } ?? false
        case .card: isTaken = !hotkeys.isFree(chord)
        // The capture screen reads the keyboard itself, so there is nothing to ask.
        case .capture: isTaken = false
        }
        return isTaken ? "Another app is using \(chord.label), so it won’t work here until that app lets go of it." : nil
    }
}
