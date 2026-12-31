import AppKit
import Carbon
import CoreGraphics
import Foundation
import Testing
@testable import DocShot

// Ported from DocShot for Windows (Tests/KeyTests.cs), with the Mac's own keys and rules.

private func chord(_ text: String) -> KeyChord { KeyChord(text: text)! }

private func problem(_ command: KeyCommand, _ text: String) -> KeyProblem? {
    Keymap.defaults.problem(with: chord(text), for: command)
}

private func global(_ map: Keymap) -> [ShortcutAction: KeyChord] {
    var chords: [ShortcutAction: KeyChord] = [:]
    for action in ShortcutAction.allCases { chords[action] = map[action.command] }
    return chords
}

@Suite("Key chords")
struct KeyChordTests {
    @Test("Shortcuts read back as they are written, and nonsense doesn't")
    func roundTrip() {
        for text in ["⌃⌥⌘s", "esc", "space", "`", "⇧⌘.", "F5", "⌘+", "+", "⇧pageUp", "forwardDelete"] {
            #expect(KeyChord(text: text)?.text == text)
        }
        for text in ["", "⌘", "⇧⌘", "banana", "F25", "⌘⌃", "  "] { #expect(KeyChord(text: text) == nil, "\(text)") }
    }

    @Test("Keys are named by place, or by what they type")
    func fromKeyboard() {
        #expect(KeyChord(keyCode: 53, character: "\u{1b}", modifiers: []) == KeyChord("esc"))
        #expect(KeyChord(keyCode: 76, character: "\u{3}", modifiers: []) == KeyChord("return"))
        #expect(KeyChord(keyCode: 49, character: " ", modifiers: .command) == KeyChord("space", .command))
        #expect(KeyChord(keyCode: 15, character: "R", modifiers: []) == KeyChord("r"))
        #expect(KeyChord(keyCode: 96, character: "\u{F708}", modifiers: []) == KeyChord("F5"))
        #expect(KeyChord(keyCode: 0, character: nil, modifiers: []) == nil)
        #expect(KeyChord(keyCode: 71, character: "\u{F739}", modifiers: []) == nil)
    }

    @Test("Labels use the Mac's symbols, in its order")
    func labels() {
        #expect(KeyChord("s", [.command, .control, .option]).label == "⌃⌥⌘S")
        #expect(KeyChord("return").label == "↵")
        #expect(KeyChord("delete", .command).label == "⌘⌫")
    }

    @Test("Option is no help while typing; Command and Control are")
    func typing() {
        for text in ["c", "⇧c", "⌥c", "space", "return", "left"] { #expect(chord(text).isTyping, "\(text)") }
        for text in ["⌘c", "⌃c", "esc", "F5"] { #expect(!chord(text).isTyping, "\(text)") }
    }

    @Test("A global shortcut is the same chord on both sides", arguments: ["⌃⌥⌘s", "⇧⌘F5", "⌃⌥space", "⌘return"])
    func bindings(text: String) {
        let code = chord(text).fixedKeyCode.map { UInt32($0) } ?? UInt32(kVK_ANSI_S)
        #expect(ShortcutBinding(chord: chord(text), keyCode: code).chord == chord(text))
    }

    @Test("Space saved by an older build as a blank is still Space")
    func oldSpace() {
        let old = ShortcutBinding(keyCode: UInt32(kVK_Space), modifiers: UInt32(controlKey | optionKey), keyDisplay: " ")
        #expect(old.chord == chord("⌃⌥space"))
    }

    @Test("The usual global shortcuts read as they always did")
    func defaultBindings() {
        #expect(ShortcutAction.screenshot.defaultBinding.chord == chord("⌃⌥⌘s"))
        #expect(KeyChord("s", [.control, .option, .command]).label == ShortcutAction.screenshot.defaultBinding.shortcutDisplay)
    }
}

@Suite("Keymap")
struct KeymapTests {
    @Test("The usual shortcuts are allowed and never clash")
    func defaults() {
        for command in KeyCommand.allCases {
            #expect(Keymap.defaults[command] != nil, "\(command)")
            #expect(Keymap.defaults.problem(with: command.defaultChord, for: command) == nil, "\(command)")
        }
    }

    @Test("Every tool, action and card button has a command of its own")
    func everythingIsCovered() {
        #expect(Set(AnnotationTool.allCases.map(\.command)).count == AnnotationTool.allCases.count)
        #expect(Set(ShortcutAction.allCases.map(\.command)) == Set(KeyCommand.all(in: .anywhere)))
        #expect(Set(PreviewThumbnailAction.allCases.map(\.command)) == Set(KeyCommand.all(in: .card)))
        #expect(Set(KeyCommand.allCases.map(\.name)).count > 30)
    }

    @Test("A card can use a key by itself, even one a tool uses")
    func cardKeys() {
        #expect(problem(.cardCopy, "c") == nil)
        #expect(problem(.cardRecapture, "r") == nil)
        #expect(problem(.cardClose, "esc") == nil)
    }

    @Test("A key already in use says what for, and moves only when told to")
    func conflict() {
        let found = problem(.arrow, "r")
        #expect(found?.owner == .rectangle)
        #expect(found?.isBlocked == false)
        #expect(found?.message.contains("Rectangle") == true)
        let map = Keymap.defaults.setting(.arrow, to: chord("r"))
        #expect(map.label(.arrow) == "R")
        #expect(map.label(.rectangle) == "")
    }

    @Test("A shortcut that works anywhere clashes with the capture screen and the card")
    func anywhere() {
        #expect(problem(.cardCopy, "⌃⌥⌘s")?.owner == .takeScreenshot)
        #expect(problem(.blur, "⌃⌥⌘s")?.owner == .takeScreenshot)
        let map = Keymap.defaults.setting(.takeScreenshot, to: chord("⌘c"))
        #expect(map[.copy] == nil)
        #expect(map[.cardCopy] == nil)
    }

    @Test("A global shortcut never takes a key people type with")
    func typingKeys() {
        for text in ["c", "⇧c", "space", "return", "esc", "left"] {
            #expect(problem(.takeScreenshot, text)?.isBlocked == true, "\(text)")
        }
        for text in ["⌘e", "F5", "⌥q", "⌥⇧s"] { #expect(problem(.takeScreenshot, text)?.isBlocked == false, "\(text)") }
        for text in ["⇧⌘7", "⌃⌥⌘q", "⌃F5", "⌥⌘g"] { #expect(problem(.takeScreenshot, text) == nil, "\(text)") }
        #expect(Keymap.defaults.setting(.takeScreenshot, to: chord("c")) == .defaults)
    }

    @Test("macOS's own shortcuts and the ways out stay put")
    func reserved() {
        for command in [KeyCommand.takeScreenshot, .arrow, .cardCopy] {
            for text in ["⌘tab", "⌘q", "⌘space", "⌥⌘esc", "⇧⌘q"] {
                #expect(problem(command, text)?.isBlocked == true, "\(text)")
            }
        }
        #expect(problem(.arrow, "esc")?.isBlocked == true)
        #expect(problem(.arrow, "⇧up")?.isBlocked == true)
    }

    @Test("Spare keys give way to anything they are set for")
    func spareKeys() {
        #expect(Keymap.defaults.find(chord("e"), in: .capture) == .ellipse)
        #expect(Keymap.defaults.find(chord("⌘y"), in: .capture) == .redo)
        #expect(Keymap.defaults.find(chord("return"), in: .card) == .cardCopy)
        #expect(Keymap.defaults.setting(.eyedropper, to: chord("e")).find(chord("e"), in: .capture) == .eyedropper)
        #expect(Keymap.defaults.setting(.ellipse, to: nil).find(chord("e"), in: .capture) == nil)
        #expect(!Keymap.defaults.setting(.cardSave, to: chord("return")).cardKeys.contains { $0.command == .cardCopy && $0.chord == chord("return") })
    }

    @Test("Shift makes no difference unless a shortcut asks for it")
    func shift() {
        #expect(Keymap.defaults.find(chord("⇧r"), in: .capture) == .rectangle)
        let map = Keymap.defaults.setting(.arrow, to: chord("⇧r"))
        #expect(map.find(chord("⇧r"), in: .capture) == .arrow)
        #expect(map.find(chord("r"), in: .capture) == .rectangle)
    }

    @Test("Changes survive being saved, even a swap, and only they are saved")
    func saving() {
        let map = Keymap.defaults.setting(.arrow, to: chord("r")).setting(.rectangle, to: chord("a"))
            .setting(.cardCopy, to: chord("c")).setting(.blur, to: nil)
        #expect(map.saved == ["arrow": "r", "rectangle": "a", "cardCopy": "c", "blur": ""])
        #expect(Keymap(saved: map.saved, global: global(map)) == map)
        #expect(Keymap.defaults.saved.isEmpty)
        #expect(Keymap(saved: [:], global: global(.defaults)) == .defaults)
    }

    @Test("Damaged or clashing saved keys do no harm")
    func damaged() {
        let saved: [String: Any] = ["arrow": "banana", "line": 5, "pen": "⌘q", "blur": "q", "redact": "q", "nonsense": "x"]
        let map = Keymap(saved: saved, global: global(.defaults))
        #expect(map.label(.arrow) == "A")
        #expect(map.label(.line) == "L")
        #expect(map.label(.pen) == "F")
        #expect([KeyCommand.blur, .redact].filter { map.label($0) == "Q" }.count == 1)
    }

    @Test("A global shortcut chosen earlier keeps its key from the capture screen")
    func olderGlobal() {
        var chords = global(.defaults)
        chords[.record] = chord("⌘s")
        let map = Keymap(saved: [:], global: chords)
        #expect(map[.record] == chord("⌘s"))
        #expect(map[.save] == nil)
        #expect(map[.cardSave] == nil)
    }

    @Test("Tooltips show the shortcut, and only the name when there is none")
    func tooltips() {
        #expect(Keymap.defaults.titled("Undo", .undo) == "Undo (⌘Z)")
        #expect(Keymap.defaults.setting(.undo, to: nil).titled("Undo", .undo) == "Undo")
        #expect(PreviewThumbnailAction.save.help(.defaults) == "Save a PNG (⌘S)")
        #expect(AnnotationTool.arrow.tooltip(key: "") == "Arrow")
    }

    // MARK: The editor

    @Test("The editor shares the tool and size keys, but keeps its own")
    func editor() {
        let map = Keymap.defaults
        #expect(map.findInEditor(chord("a")) == .arrow)
        #expect(map.findInEditor(chord("c")) == .region)
        #expect(map.findInEditor(chord("]")) == .bigger)
        #expect(map.findInEditor(chord("⇧⌘.")) == .textBigger)
        for text in ["tab", "return", "⌘c", "⌘s", "space", "g"] { #expect(map.findInEditor(chord(text)) == nil, "\(text)") }
        #expect(map.setting(.arrow, to: chord("⌘k")).findInEditor(chord("⌘k")) == nil)
        #expect(map.setting(.arrow, to: chord("q")).editorLabel(.arrow) == "Q")
        #expect(map.editorLabel(.crop) == "C")
        #expect(map.setting(.arrow, to: chord("c")).editorLabel(.crop) == "")
        #expect(EditorKeyCommand.resolve(
            characters: "q", keyCode: 12, hasCommandModifiers: false, isEditingText: false, keys: map.setting(.arrow, to: chord("q"))
        ) == .selectTool(.arrow))
    }

    @Test("The text size keys work while typing, unless they were set to a key that types")
    func textSize() {
        #expect(EditorKeyCommand.textSizeStep(chord("⇧⌘."), isEditingText: true, keys: .defaults) == true)
        #expect(EditorKeyCommand.textSizeStep(chord("⇧⌘,"), isEditingText: true, keys: .defaults) == false)
        #expect(EditorKeyCommand.textSizeStep(chord("⌘."), isEditingText: true, keys: .defaults) == nil)
        let map = Keymap.defaults.setting(.textBigger, to: chord("k"))
        #expect(EditorKeyCommand.textSizeStep(chord("k"), isEditingText: true, keys: map) == nil)
        #expect(EditorKeyCommand.textSizeStep(chord("k"), isEditingText: false, keys: map) == true)
    }
}

@Suite("Preview card keys")
struct CardKeyWatchTests {
    private let rest = CGPoint(x: 10, y: 10), moved = CGPoint(x: 11, y: 10)

    @Test("A card that appears under a still pointer never takes a key people type with")
    func still() {
        var watch = CardKeyWatch()
        #expect(watch.held(at: 0) == .none)
        watch.entered(at: rest)
        #expect(watch.held(at: 0) == .notTyped)
        watch.moved(to: rest, at: 1)
        #expect(watch.held(at: 1) == .notTyped)
    }

    @Test("A real move gives those keys for four seconds, and each move starts them again")
    func moving() {
        var watch = CardKeyWatch()
        watch.entered(at: rest)
        watch.moved(to: moved, at: 10)
        #expect(watch.held(at: 13.9) == .all)
        #expect(watch.typingSecondsLeft(at: 13) == 1)
        #expect(watch.held(at: 14) == .notTyped)
        watch.moved(to: rest, at: 20)
        watch.moved(to: moved, at: 23)
        #expect(watch.held(at: 26) == .all)
    }

    @Test("Leaving lets every key go at once")
    func leaving() {
        var watch = CardKeyWatch()
        watch.entered(at: rest)
        watch.moved(to: moved, at: 1)
        watch.left()
        #expect(watch.held(at: 1) == .none)
        watch.moved(to: rest, at: 2)
        #expect(watch.held(at: 2) == .none)
    }

    @Test("Keys with Command, and Escape, work the whole time")
    func which() {
        #expect(CardKeyWatch.Held.notTyped.includes(chord("⌘c")))
        #expect(CardKeyWatch.Held.notTyped.includes(chord("esc")))
        #expect(!CardKeyWatch.Held.notTyped.includes(chord("c")))
        #expect(CardKeyWatch.Held.all.includes(chord("c")))
        #expect(!CardKeyWatch.Held.none.includes(chord("⌘c")))
    }
}
