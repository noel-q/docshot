import Carbon
import Foundation
import Testing
@testable import DocShot

/// Over scratch preferences, and with no handlers, so nothing is registered with the system.
@MainActor
@Suite("Key settings")
struct KeySettingsTests {
    private func withDefaults(_ body: (UserDefaults) throws -> Void) rethrows {
        let name = "DocShotTests.KeySettings.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        defer { defaults.removePersistentDomain(forName: name) }
        try body(defaults)
    }

    private func open(_ defaults: UserDefaults) -> (keys: KeySettings, hotkeys: HotkeyService) {
        let hotkeys = HotkeyService(store: ShortcutStore(defaults: defaults))
        return (KeySettings(defaults: defaults, hotkeys: hotkeys), hotkeys)
    }

    @Test("Changes in every place come back after a relaunch, and only they are saved")
    func relaunch() {
        withDefaults { defaults in
            let (keys, hotkeys) = open(defaults)
            #expect(keys.map == .defaults)
            #expect(keys.set(.arrow, to: KeyChord("q")) == nil)
            #expect(keys.set(.cardCopy, to: KeyChord("c")) == nil)
            #expect(keys.set(.takeScreenshot, to: KeyChord("F6", .control)) == nil)
            #expect(hotkeys.binding(for: .screenshot).keyCode == UInt32(kVK_F6))
            #expect(defaults.dictionary(forKey: KeySettings.savedKey) as? [String: String] == ["arrow": "q", "cardCopy": "c"])
            #expect(open(defaults).keys.map == keys.map)
        }
    }

    @Test("A global shortcut can be removed, stays removed, and can be put back")
    func clearing() {
        withDefaults { defaults in
            let (keys, hotkeys) = open(defaults)
            #expect(keys.set(.record, to: nil) == nil)
            #expect(hotkeys.isCleared(.record))
            #expect(hotkeys.label(for: .record) == "")
            #expect(open(defaults).keys.map[.record] == nil)
            #expect(keys.set(.record, to: KeyCommand.record.defaultChord) == nil)
            #expect(hotkeys.isUsingDefault(.record))
            #expect(open(defaults).keys.map == .defaults)
        }
    }

    @Test("Two global shortcuts can take each other's keys")
    func moving() {
        withDefaults { defaults in
            let (keys, hotkeys) = open(defaults)
            #expect(keys.set(.takeScreenshot, to: KeyCommand.record.defaultChord, keyCode: UInt32(kVK_ANSI_R)) == nil)
            #expect(hotkeys.isCleared(.record))
            #expect(hotkeys.binding(for: .screenshot).chord == KeyCommand.record.defaultChord)
            #expect(keys.set(.record, to: KeyCommand.takeScreenshot.defaultChord, keyCode: UInt32(kVK_ANSI_S)) == nil)
            #expect(open(defaults).keys.map == keys.map)
        }
    }

    @Test("The key that was pressed is the one registered, even for the usual shortcut")
    func pressedKey() {
        withDefaults { defaults in
            let (keys, hotkeys) = open(defaults)
            #expect(keys.set(.takeScreenshot, to: KeyCommand.takeScreenshot.defaultChord, keyCode: UInt32(kVK_ANSI_Semicolon)) == nil)
            #expect(hotkeys.binding(for: .screenshot).keyCode == UInt32(kVK_ANSI_Semicolon))
            #expect(keys.map == .defaults)
        }
    }

    @Test("A shortcut put back after a failed change is saved, not left removed")
    func restoring() {
        withDefaults { defaults in
            let (_, hotkeys) = open(defaults)
            let old = hotkeys.binding(for: .record)
            hotkeys.clear(.record)
            hotkeys.restore(old, for: .record)
            #expect(!ShortcutStore(defaults: defaults).isCleared(.record))
            #expect(open(defaults).keys.map == .defaults)
        }
    }

    @Test("Resetting everything leaves nothing saved")
    func resetAll() {
        withDefaults { defaults in
            let (keys, hotkeys) = open(defaults)
            keys.set(.blur, to: nil)
            keys.set(.openHistory, to: nil)
            #expect(keys.resetAll() == nil)
            #expect(keys.map == .defaults)
            #expect(hotkeys.cleared.isEmpty)
            #expect(defaults.dictionary(forKey: KeySettings.savedKey) == nil)
        }
    }

    @Test("A key the keyboard has is found by what it types")
    func layout() {
        // Every Latin layout has these somewhere.
        for key in ["a", "1", "space", "F5"] {
            let code = KeyLayout.keyCode(for: KeyChord(key))
            #expect(code != nil, "\(key)")
        }
    }
}
