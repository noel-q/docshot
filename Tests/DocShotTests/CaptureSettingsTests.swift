import Foundation
import Testing
@testable import DocShot

@Suite("Capture settings")
struct CaptureSettingsTests {
    /// A throwaway defaults domain, so nothing touches the real preferences.
    private func withDefaults(_ body: (UserDefaults) throws -> Void) rethrows {
        let name = "DocShotTests.CaptureSettings.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        defer { defaults.removePersistentDomain(forName: name) }
        try body(defaults)
    }

    @Test("Copying is on unless it was turned off, and damage is ignored")
    func copying() {
        withDefaults { defaults in
            #expect(CaptureSettings(defaults: defaults) == CaptureSettings())
            #expect(CaptureSettings(defaults: defaults).copiesAutomatically)
            defaults.set("no", forKey: CaptureSettings.Key.copiesAutomatically)
            #expect(CaptureSettings(defaults: defaults).copiesAutomatically)
            defaults.set(false, forKey: CaptureSettings.Key.copiesAutomatically)
            #expect(!CaptureSettings(defaults: defaults).copiesAutomatically)
        }
    }

    @Test("The card shows for 8 seconds unless a sensible time was set")
    func cardTime() {
        withDefaults { defaults in
            for bad in [0, 9999, "5"] as [Any] {
                defaults.set(bad, forKey: CaptureSettings.Key.cardSeconds)
                #expect(CaptureSettings(defaults: defaults).cardSeconds == 8)
            }
            defaults.set(20, forKey: CaptureSettings.Key.cardSeconds)
            #expect(CaptureSettings(defaults: defaults).cardSeconds == 20)
        }
    }

    @Test("A card gets the keyboard only when someone asked for that")
    func cardKeyboard() {
        withDefaults { defaults in
            #expect(!CaptureSettings(defaults: defaults).cardTakesKeyboard)
            defaults.set("yes", forKey: CaptureSettings.Key.cardTakesKeyboard)
            #expect(!CaptureSettings(defaults: defaults).cardTakesKeyboard)
            defaults.set(true, forKey: CaptureSettings.Key.cardTakesKeyboard)
            #expect(CaptureSettings(defaults: defaults).cardTakesKeyboard)
        }
    }

    @Test("The last options used come back; nothing saved, or damage, gives the defaults")
    func rememberedStyle() {
        withDefaults { defaults in
            #expect(MarkStyle.remembered(in: defaults) == MarkStyle())
            var style = MarkStyle()
            style.colour = .green
            style.extras.shadow = true
            style.remember(in: defaults)
            #expect(MarkStyle.remembered(in: defaults) == style)
            defaults.set(Data("oops".utf8), forKey: CaptureSettings.Key.style)
            #expect(MarkStyle.remembered(in: defaults) == MarkStyle())
        }
    }
}
