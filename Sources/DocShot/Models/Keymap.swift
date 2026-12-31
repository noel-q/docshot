import Foundation

/// Everything a shortcut can be set for.
public enum KeyCommand: String, CaseIterable, Identifiable, Sendable {
    case takeScreenshot, takeAndCopy, record, openHistory
    case region, select, rectangle, ellipse, arrow, line, pen, text, step, highlight, redact, blur, pixelate, eyedropper
    case copy, save, float, edit, finish, everything, thisDisplay
    case undo, redo, bringBack, retake, delete, bigger, smaller, textBigger, textSmaller
    case cardCopy, cardSave, cardEdit, cardFloat, cardRecapture, cardClose

    public var id: String { rawValue }

    /// Where a shortcut works: in any app, on the capture screen, or with the pointer on a card.
    public enum Scope: Equatable, Sendable { case anywhere, capture, card }

    public var scope: Scope {
        switch self {
        case .takeScreenshot, .takeAndCopy, .record, .openHistory: return .anywhere
        case .cardCopy, .cardSave, .cardEdit, .cardFloat, .cardRecapture, .cardClose: return .card
        default: return .capture
        }
    }

    public static func all(in scope: Scope) -> [KeyCommand] { allCases.filter { $0.scope == scope } }

    /// The global shortcut this is, which is saved and registered by `HotkeyService`.
    public var action: ShortcutAction? { ShortcutAction.allCases.first { $0.command == self } }

    /// The tool it chooses.
    public var tool: AnnotationTool? { AnnotationTool.allCases.first { $0.command == self } }

    public var name: String {
        if let action { return action.title }
        switch self {
        case .region: return "Region"
        case .select: return "Select and move"
        case .eyedropper: return "Pick a colour from the screen"
        case .copy: return "Finish and copy"
        case .save: return "Finish and save"
        case .float: return "Finish and float"
        case .edit: return "Finish in the editor"
        case .finish: return "Finish"
        case .everything: return "Take every display"
        case .thisDisplay: return "Take this display"
        case .undo: return "Undo"
        case .redo: return "Redo"
        case .bringBack: return "Bring back the last drawings"
        case .retake: return "Take the picture again"
        case .delete: return "Delete the mark or region"
        case .bigger: return "Thicker or stronger"
        case .smaller: return "Thinner or weaker"
        case .textBigger: return "Bigger text"
        case .textSmaller: return "Smaller text"
        case .cardCopy: return "Copy"
        case .cardSave: return "Save"
        case .cardEdit: return "Edit"
        case .cardFloat: return "Float"
        case .cardRecapture: return "Recapture"
        case .cardClose: return "Close"
        default: return tool?.rawValue ?? rawValue
        }
    }

    public var defaultChord: KeyChord {
        if let action { return action.defaultBinding.chord }
        switch self {
        case .region: return KeyChord("tab")
        case .select: return KeyChord("v")
        case .rectangle: return KeyChord("r")
        case .ellipse: return KeyChord("o")
        case .arrow: return KeyChord("a")
        case .line: return KeyChord("l")
        case .pen: return KeyChord("f")
        case .text: return KeyChord("t")
        case .step: return KeyChord("n")
        case .highlight: return KeyChord("h")
        case .redact: return KeyChord("x")
        case .blur: return KeyChord("b")
        case .pixelate: return KeyChord("p")
        case .eyedropper: return KeyChord("i")
        case .copy, .cardCopy: return KeyChord("c", .command)
        case .save, .cardSave: return KeyChord("s", .command)
        case .float, .cardFloat: return KeyChord("f", .command)
        case .edit, .cardEdit: return KeyChord("e", .command)
        case .finish: return KeyChord("return")
        case .everything: return KeyChord("space")
        case .thisDisplay: return KeyChord("`")
        case .undo: return KeyChord("z", .command)
        case .redo: return KeyChord("z", [.shift, .command])
        case .bringBack: return KeyChord("g")
        case .retake, .cardRecapture: return KeyChord("r", .command)
        case .delete: return KeyChord("delete")
        case .bigger: return KeyChord("]")
        case .smaller: return KeyChord("[")
        case .textBigger: return KeyChord(".", [.shift, .command])
        case .textSmaller: return KeyChord(",", [.shift, .command])
        case .cardClose: return KeyChord("esc")
        case .takeScreenshot, .takeAndCopy, .record, .openHistory: return KeyChord("?")
        }
    }
}

extension ShortcutAction {
    public var command: KeyCommand {
        switch self {
        case .screenshot: return .takeScreenshot
        case .screenshotCopy: return .takeAndCopy
        case .record: return .record
        case .openWindow: return .openHistory
        }
    }
}

extension AnnotationTool {
    /// The shortcut that chooses this tool. The editor's crop tool is the capture screen's region.
    public var command: KeyCommand {
        switch self {
        case .select: return .select
        case .arrow: return .arrow
        case .rectangle: return .rectangle
        case .ellipse: return .ellipse
        case .text: return .text
        case .highlighter: return .highlight
        case .redaction: return .redact
        case .crop: return .region
        case .line: return .line
        case .pen: return .pen
        case .step: return .step
        case .blur: return .blur
        case .pixelate: return .pixelate
        case .eyedropper: return .eyedropper
        }
    }
}

/// Why a shortcut can't be used, or shouldn't be without a second thought.
public struct KeyProblem: Equatable, Sendable {
    public let message: String
    /// It can't be used at all. Otherwise it is up to whoever is setting it.
    public let isBlocked: Bool
    /// What already has it, and would lose it.
    public let owner: KeyCommand?

    init(_ message: String, isBlocked: Bool, owner: KeyCommand? = nil) {
        self.message = message
        self.isBlocked = isBlocked
        self.owner = owner
    }
}

/// Which keys do what. A changed one is a new map, so nothing sees it half changed.
public struct Keymap: Equatable, Sendable {
    /// Commands with no shortcut are missing.
    private var chords: [KeyCommand: KeyChord]

    public static let defaults = Keymap(
        chords: Dictionary(uniqueKeysWithValues: KeyCommand.allCases.map { ($0, $0.defaultChord) })
    )

    private init(chords: [KeyCommand: KeyChord]) { self.chords = chords }

    /// Second keys for the same thing. They give way to anything they are set for.
    private static let spare: [(chord: KeyChord, command: KeyCommand)] = [
        (KeyChord("e"), .ellipse), (KeyChord("c"), .region), (KeyChord("y", .command), .redo),
        (KeyChord("forwardDelete"), .delete), (KeyChord("return"), .cardCopy),
        // Where > and < share a key of their own.
        (KeyChord("<", [.shift, .command]), .textBigger), (KeyChord("<", .command), .textSmaller),
    ]

    /// macOS keeps these for itself, or people rely on them too much to lose them.
    private static let reserved: Set<KeyChord> = [
        KeyChord("tab", .command), KeyChord("tab", [.shift, .command]), KeyChord("`", .command),
        KeyChord("q", .command), KeyChord("q", [.shift, .command]), KeyChord("q", [.control, .command]),
        KeyChord("q", [.option, .shift, .command]),
        KeyChord("space", .command), KeyChord("space", [.option, .command]), KeyChord("space", .control),
        KeyChord("space", [.control, .option]), KeyChord("space", [.control, .command]),
        KeyChord("esc", [.option, .command]), KeyChord("esc", [.option, .shift, .command]),
        KeyChord("up", .control), KeyChord("down", .control), KeyChord("left", .control), KeyChord("right", .control),
    ]

    // MARK: Reading

    public subscript(command: KeyCommand) -> KeyChord? { chords[command] }

    /// The shortcut as people read it, or nothing when there isn't one.
    public func label(_ command: KeyCommand) -> String { chords[command]?.label ?? "" }

    /// The name of a button with its shortcut, for its tooltip.
    public func titled(_ name: String, _ command: KeyCommand) -> String {
        chords[command].map { "\(name) (\($0.label))" } ?? name
    }

    public func isDefault(_ command: KeyCommand) -> Bool { chords[command] == command.defaultChord }

    /// What a press does on the capture screen or a card.
    public func find(_ chord: KeyChord, in scope: KeyCommand.Scope) -> KeyCommand? {
        if let command = exactly(chord, in: scope) { return command }
        // Shift changes nothing unless a shortcut asks for it, so Caps Lock habits still work.
        guard chord.modifiers.contains(.shift) else { return nil }
        return exactly(KeyChord(chord.key, chord.modifiers.subtracting(.shift)), in: scope)
    }

    private func exactly(_ chord: KeyChord, in scope: KeyCommand.Scope) -> KeyCommand? {
        KeyCommand.all(in: scope).first { chords[$0] == chord }
            ?? Self.spare.first { $0.chord == chord && $0.command.scope == scope && chords[$0.command] != nil }?.command
    }

    /// Every key that works on a card, spare ones too. The place of each stays the same until a
    /// shortcut is changed.
    public var cardKeys: [(chord: KeyChord, command: KeyCommand)] {
        let set = KeyCommand.all(in: .card).compactMap { command in chords[command].map { (chord: $0, command: command) } }
        let extra = Self.spare.filter { spare in
            spare.command.scope == .card && chords[spare.command] != nil && !set.contains { $0.chord == spare.chord }
        }
        // A global shortcut has its key already.
        return (set + extra).filter { entry in
            !KeyCommand.all(in: .anywhere).contains { chords[$0] == entry.chord }
        }
    }

    // MARK: The editor

    /// What a key does in the editor. It shares the tool and size keys, but only those pressed
    /// by themselves: its own Command keys, Return, Delete, Escape, Tab and arrows never move.
    /// The text size keys work with Command, because typing needs the rest.
    public func findInEditor(_ chord: KeyChord) -> KeyCommand? {
        guard let command = find(chord, in: .capture) else { return nil }
        if command == .textBigger || command == .textSmaller { return command }
        guard command.tool != nil || command == .bigger || command == .smaller else { return nil }
        return Self.worksInEditor(chord) ? command : nil
    }

    private static func worksInEditor(_ chord: KeyChord) -> Bool {
        chord.modifiers.isSubset(of: .shift) && (chord.key.count == 1 || chord.isFunctionKey)
    }

    /// The key that chooses a tool in the editor, or nothing when it has none there.
    public func editorLabel(_ tool: AnnotationTool) -> String {
        guard let chord = chords[tool.command] else { return "" }
        if Self.worksInEditor(chord) { return chord.label }
        // Tab moves between fields there, so the crop tool goes by its spare key.
        let spare = Self.spare.first { $0.command == tool.command && Self.worksInEditor($0.chord) }?.chord
        return spare.flatMap { findInEditor($0) == tool.command ? $0.label : nil } ?? ""
    }

    // MARK: Changing

    /// The capture screen covers the cards, so those two can share keys. A shortcut that works
    /// anywhere is taken before either of them would see it.
    private static func meet(_ a: KeyCommand, _ b: KeyCommand) -> Bool {
        a.scope == b.scope || a.scope == .anywhere || b.scope == .anywhere
    }

    private func owner(of chord: KeyChord, besides command: KeyCommand) -> KeyCommand? {
        KeyCommand.allCases.first { $0 != command && chords[$0] == chord && Self.meet($0, command) }
    }

    /// What stands in the way of using a shortcut. Nil when nothing does.
    public func problem(with chord: KeyChord, for command: KeyCommand) -> KeyProblem? {
        guard chord.isKnown else { return KeyProblem("DocShot can’t use that key.", isBlocked: true) }
        if Self.reserved.contains(chord) { return KeyProblem("macOS uses \(chord.label) itself.", isBlocked: true) }
        let isBare = chord.modifiers.isDisjoint(with: [.command, .control, .option])
        switch command.scope {
        case .capture:
            if chord.key == "esc" {
                return KeyProblem("esc always goes back a step on the capture screen.", isBlocked: true)
            }
            if chord.isArrow, isBare {
                return KeyProblem("The arrow keys always nudge what is selected.", isBlocked: true)
            }
        case .anywhere:
            if isBare, chord.isTyping || chord.key == "esc" {
                return KeyProblem(
                    "\(chord.label) would stop working in every other app. Add ⌘, ⌃ or ⌥ to it.", isBlocked: true
                )
            }
        case .card:
            break
        }
        if let owner = owner(of: chord, besides: command) {
            return KeyProblem(
                "\(chord.label) is already used for “\(owner.name)”\(Self.place(of: owner, from: command)).",
                isBlocked: false, owner: owner
            )
        }
        if command.scope == .anywhere, !Self.isSafeAnywhere(chord) {
            return KeyProblem("\(chord.label) would stop working in every other app while DocShot is running.", isBlocked: false)
        }
        return nil
    }

    /// Two or more modifiers with Command or Control among them are rarely used by other apps.
    private static func isSafeAnywhere(_ chord: KeyChord) -> Bool {
        if chord.isFunctionKey { return !chord.modifiers.isDisjoint(with: [.command, .control, .option]) }
        return chord.modifiers.count >= 2 && !chord.modifiers.isDisjoint(with: [.command, .control])
    }

    private static func place(of other: KeyCommand, from command: KeyCommand) -> String {
        guard other.scope != command.scope else { return "" }
        switch other.scope {
        case .anywhere: return ", which works everywhere"
        case .capture: return " on the capture screen"
        case .card: return " on the preview card"
        }
    }

    /// The map with one shortcut changed, or removed with nil. Whatever had the key goes without.
    /// Asking for one that isn't allowed changes nothing.
    public func setting(_ command: KeyCommand, to chord: KeyChord?) -> Keymap {
        var next = self
        if let chord {
            if problem(with: chord, for: command)?.isBlocked == true { return self }
            for other in KeyCommand.allCases where other != command && chords[other] == chord && Self.meet(other, command) {
                next.chords[other] = nil
            }
        }
        next.chords[command] = chord
        return next
    }

    // MARK: Saving

    /// Only what was changed is saved, so better defaults later still reach everyone else. The
    /// global shortcuts are saved by `ShortcutStore`. An empty text is a shortcut removed.
    public var saved: [String: String] {
        var saved: [String: String] = [:]
        for command in KeyCommand.allCases where command.scope != .anywhere && !isDefault(command) {
            saved[command.rawValue] = chords[command]?.text ?? ""
        }
        return saved
    }

    /// Anything damaged or not allowed keeps its default. A key saved for two things goes to the
    /// first of them.
    /// - Parameter global: the global shortcuts in force, without any that were removed.
    public init(saved: [String: Any], global: [ShortcutAction: KeyChord]) {
        var map = Keymap(chords: [:])
        for (action, chord) in global { map.chords[action.command] = chord }
        var waiting: [KeyCommand] = []
        for command in KeyCommand.allCases where command.scope != .anywhere {
            guard let text = saved[command.rawValue] as? String else {
                waiting.append(command)
                continue
            }
            if text.isEmpty { continue }
            if let chord = KeyChord(text: text), map.problem(with: chord, for: command) == nil {
                map.chords[command] = chord
            } else {
                waiting.append(command)
            }
        }
        // The usual ones last, where nothing changed has taken their key.
        for command in waiting where map.owner(of: command.defaultChord, besides: command) == nil {
            map.chords[command] = command.defaultChord
        }
        self = map
    }
}

/// Which of a card's keys DocShot may take now. The app in use still has the keyboard, so a key
/// people type with is taken only for a few seconds after the pointer really moves over a card,
/// and never because a card appeared under a pointer at rest.
public struct CardKeyWatch: Equatable, Sendable {
    public enum Held: Equatable, Sendable {
        case none
        /// Those that no one types with.
        case notTyped
        case all

        public func includes(_ chord: KeyChord) -> Bool { self == .all || (self == .notTyped && !chord.isTyping) }
    }

    public static let typingKeySeconds: TimeInterval = 4

    private var isOver = false
    private var lastPointer = CGPoint.zero
    private var typedUntil: TimeInterval?

    public init() {}

    public mutating func entered(at pointer: CGPoint) {
        isOver = true
        lastPointer = pointer
        typedUntil = nil
    }

    public mutating func left() {
        isOver = false
        typedUntil = nil
    }

    /// Times are any clock that only goes forward.
    public mutating func moved(to pointer: CGPoint, at now: TimeInterval) {
        guard isOver, pointer != lastPointer else { return }
        lastPointer = pointer
        typedUntil = now + Self.typingKeySeconds
    }

    public func held(at now: TimeInterval) -> Held {
        guard isOver else { return .none }
        return typingSecondsLeft(at: now) > 0 ? .all : .notTyped
    }

    /// How much longer the keys people type with are taken.
    public func typingSecondsLeft(at now: TimeInterval) -> TimeInterval {
        guard isOver, let typedUntil else { return 0 }
        return max(typedUntil - now, 0)
    }
}
