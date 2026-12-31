import CoreGraphics
import Foundation

/// A key with what is held down. Keys go by what they type without Shift, or by a name such as
/// `esc` or `F5`, so a shortcut reads the same wherever it is used.
public struct KeyChord: Hashable, Sendable {
    public struct Modifiers: OptionSet, Hashable, Sendable {
        public let rawValue: Int
        public init(rawValue: Int) { self.rawValue = rawValue }

        public static let control = Modifiers(rawValue: 1)
        public static let option = Modifiers(rawValue: 2)
        public static let shift = Modifiers(rawValue: 4)
        public static let command = Modifiers(rawValue: 8)

        /// The Mac's own order.
        static let symbols: [(symbol: Character, modifier: Modifiers)] = [
            ("⌃", .control), ("⌥", .option), ("⇧", .shift), ("⌘", .command),
        ]
        var symbols: String { String(Self.symbols.filter { contains($0.modifier) }.map(\.symbol)) }
        var count: Int { Self.symbols.filter { contains($0.modifier) }.count }
    }

    public var modifiers: Modifiers
    public let key: String

    public init(_ key: String, _ modifiers: Modifiers = []) {
        self.key = key.count == 1 ? key.lowercased() : key
        self.modifiers = modifiers
    }

    /// The keys that have names: where they are on the keyboard, and how they are shown.
    private struct Name: Sendable {
        let key: String
        let code: UInt16
        let shown: String
    }

    private static let names: [Name] = [
        Name(key: "esc", code: 53, shown: "esc"), Name(key: "return", code: 36, shown: "↵"),
        Name(key: "tab", code: 48, shown: "tab"), Name(key: "space", code: 49, shown: "space"),
        Name(key: "delete", code: 51, shown: "⌫"), Name(key: "forwardDelete", code: 117, shown: "⌦"),
        Name(key: "left", code: 123, shown: "←"), Name(key: "right", code: 124, shown: "→"),
        Name(key: "down", code: 125, shown: "↓"), Name(key: "up", code: 126, shown: "↑"),
        Name(key: "home", code: 115, shown: "↖"), Name(key: "end", code: 119, shown: "↘"),
        Name(key: "pageUp", code: 116, shown: "⇞"), Name(key: "pageDown", code: 121, shown: "⇟"),
    ] + functionKeys

    private static let functionKeys: [Name] = functionKeyCodes.enumerated().map { index, code in
        let name = "F\(index + 1)"
        return Name(key: name, code: code, shown: name)
    }

    /// F1 to F20.
    private static let functionKeyCodes: [UInt16] = [
        122, 120, 99, 118, 96, 97, 98, 100, 101, 109, 103, 111, 105, 107, 113, 106, 64, 79, 80, 90,
    ]

    /// - Parameter character: what the key types with nothing held down, for a key with no name.
    public init?(keyCode: UInt16, character: String?, modifiers: Modifiers) {
        // The keypad's Enter is Return.
        if let name = Self.names.first(where: { $0.code == (keyCode == 76 ? 36 : keyCode) }) {
            self.init(name.key, modifiers)
        } else if let character, character.count == 1 {
            self.init(character, modifiers)
            guard isKnown else { return nil }
        } else {
            return nil
        }
    }

    /// Where a named key is on the keyboard. Nil for a key that goes by what it types: that
    /// depends on the keyboard layout.
    public var fixedKeyCode: UInt16? { Self.names.first { $0.key == key }?.code }

    public var isFunctionKey: Bool { key.count > 1 && key.hasPrefix("F") }
    public var isArrow: Bool { ["left", "right", "up", "down"].contains(key) }

    /// Whether someone presses this in the middle of ordinary typing. Option is no help: with a
    /// letter it types another one.
    public var isTyping: Bool {
        modifiers.isDisjoint(with: [.command, .control]) && !isFunctionKey && key != "esc"
    }

    /// Whether it is a key DocShot knows.
    public var isKnown: Bool {
        guard key.count == 1 else { return fixedKeyCode != nil }
        return !Modifiers.symbols.contains { String($0.symbol) == key } && key.unicodeScalars.allSatisfy {
            // Function and arrow keys type private characters.
            $0.value > 0x20 && $0.value != 0x7F && !(0xF700...0xF8FF).contains($0.value)
        }
    }

    /// As people read it, for example `⌃⌥⌘S`.
    public var label: String {
        modifiers.symbols + (Self.names.first { $0.key == key }?.shown ?? key.uppercased())
    }

    /// As it is saved, for example `⌃⌥⌘s` or `⌘return`.
    public var text: String { modifiers.symbols + key }

    /// Reads what `text` writes. Nil when it isn't a shortcut.
    public init?(text: String) {
        var rest = Substring(text), modifiers: Modifiers = []
        for (symbol, modifier) in Modifiers.symbols where rest.first == symbol {
            rest.removeFirst()
            modifiers.insert(modifier)
        }
        self.init(String(rest), modifiers)
        guard isKnown else { return nil }
    }

    /// The same key as it was labelled when a global shortcut was saved, in either case.
    init(savedLabel: String, _ modifiers: Modifiers) {
        let name = Self.names.first {
            $0.key.lowercased() == savedLabel.lowercased() || $0.shown.lowercased() == savedLabel.lowercased()
        }
        self.init(name?.key ?? savedLabel, modifiers)
    }

    /// The label a global shortcut is saved with.
    var savedLabel: String { Self.names.first { $0.key == key }?.shown ?? key.uppercased() }
}
