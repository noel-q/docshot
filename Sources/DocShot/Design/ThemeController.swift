import AppKit
import SwiftUI

/// The accent in use, readable from `NSColor` dynamic providers, which AppKit may call off the
/// main thread while drawing.
final class ActiveThemeBox: @unchecked Sendable {
    private let lock = NSLock()
    private var value: AccentChoice

    init(_ value: AccentChoice) {
        self.value = value
    }

    var theme: ColorTheme {
        get { choice.theme }
        set { choice = AccentChoice(theme: newValue, custom: choice.custom) }
    }

    var choice: AccentChoice {
        get {
            lock.lock()
            defer { lock.unlock() }
            return value
        }
        set {
            lock.lock()
            value = newValue
            lock.unlock()
        }
    }
}

/// Owns the chosen colour theme (C0.7), a custom accent in its place, and light or dark. Views that use `DesignTokens` observe it, so a change
/// in Settings redraws every open window at once without rebuilding any view state.
@MainActor
public final class ThemeController: ObservableObject {
    public static let shared = ThemeController(store: defaultStore)

    /// Read by the dynamic colours in `DesignTokens`.
    nonisolated static let active = ActiveThemeBox(defaultStore.accentChoice())

    /// The real preferences; in a debug run on a scratch store (`DOCSHOT_DEBUG_STORE`), scratch
    /// preferences, so checking themes never changes the saved choice.
    nonisolated static var defaultStore: ColorThemeStore {
#if DEBUG
        if let folder = ProcessInfo.processInfo.environment["DOCSHOT_DEBUG_STORE"], !folder.isEmpty,
           let scratch = UserDefaults(suiteName: "DocShotDebugStore") {
            return ColorThemeStore(defaults: scratch)
        }
#endif
        return ColorThemeStore()
    }

    @Published public private(set) var theme: ColorTheme
    /// The custom colour is in use, in place of the theme's accent.
    @Published public private(set) var usesCustomAccent: Bool
    /// The colour last chosen, whether or not it is in use.
    @Published public private(set) var customAccent: ThemeRGB
    @Published public private(set) var appearance: AppearanceChoice
    /// Rose and Lavender, unlocked by the "in bloom" easter egg.
    @Published public private(set) var hiddenThemesUnlocked: Bool

    private let store: ColorThemeStore

    init(store: ColorThemeStore = ColorThemeStore()) {
        self.store = store
        let saved = store.accentChoice()
        Self.active.choice = saved
        self.theme = saved.theme
        self.usesCustomAccent = saved.custom != nil
        self.customAccent = store.customAccent() ?? AccentChoice.firstCustom
        self.appearance = store.appearance()
        self.hiddenThemesUnlocked = store.hiddenThemesUnlocked()
    }

    /// The themes Settings offers.
    public var choices: [ColorTheme] { ColorTheme.choices(includingHidden: hiddenThemesUnlocked) }

    /// Unlocks Rose and Lavender. Never changes the chosen theme.
    public func unlockHiddenThemes() {
        guard !hiddenThemesUnlocked else { return }
        store.unlockHiddenThemes()
        hiddenThemesUnlocked = true
    }

    public func select(_ theme: ColorTheme) {
        guard theme != self.theme || usesCustomAccent else { return }
        store.save(theme)
        Self.active.choice = AccentChoice(theme: theme)
        self.theme = theme
        usesCustomAccent = false
    }

    public func isSelected(_ theme: ColorTheme) -> Bool { theme == self.theme && !usesCustomAccent }

    /// Uses a custom colour, the one last chosen unless another is given.
    public func useCustomAccent(_ accent: ThemeRGB? = nil) {
        let wanted = accent ?? customAccent
        guard wanted != customAccent || !usesCustomAccent else { return }
        store.save(customAccent: wanted)
        Self.active.choice = AccentChoice(theme: theme, custom: wanted)
        customAccent = wanted
        usesCustomAccent = true
    }

    public func choose(_ appearance: AppearanceChoice) {
        guard appearance != self.appearance else { return }
        store.save(appearance)
        self.appearance = appearance
        applyAppearance()
    }

    /// Every window, card and capture toolbar follows the app's appearance. Called once the app
    /// is up, and after each change. `NSApp` is nil in the hostless tests.
    public func applyAppearance() {
        let wanted: NSAppearance?
        switch appearance {
        case .system: wanted = nil
        case .light: wanted = NSAppearance(named: .aqua)
        case .dark: wanted = NSAppearance(named: .darkAqua)
        }
        NSApp?.appearance = wanted
    }
}

extension NSColor {
    convenience init(themeRGB rgb: ThemeRGB) {
        self.init(srgbRed: rgb.red, green: rgb.green, blue: rgb.blue, alpha: 1.0)
    }
}
