import Foundation

/// A colour as 0xRRGGBB, with the maths the theme tests need. No AppKit, so it runs in both
/// test targets.
public struct ThemeRGB: Equatable, Sendable {
    public let hex: UInt32

    public init(_ hex: UInt32) {
        self.hex = hex
    }

    public var red: Double { Double((hex >> 16) & 0xFF) / 255.0 }
    public var green: Double { Double((hex >> 8) & 0xFF) / 255.0 }
    public var blue: Double { Double(hex & 0xFF) / 255.0 }

    /// WCAG relative luminance.
    public var relativeLuminance: Double {
        func linear(_ channel: Double) -> Double {
            channel <= 0.03928 ? channel / 12.92 : pow((channel + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * linear(red) + 0.7152 * linear(green) + 0.0722 * linear(blue)
    }

    /// The graphite tile some views draw in every theme (folder path, timeline segments).
    public static let fixedDarkTile = ThemeRGB(0x1A1D20)
    /// Text on that tile. Fixed, because themed secondary text darkens in light mode and would
    /// lose contrast on a tile that stays dark.
    public static let fixedDarkTileText = ThemeRGB(0x8A8F98)

    public static let black = ThemeRGB(0x000000)
    public static let white = ThemeRGB(0xFFFFFF)

    /// Black or white, whichever reads better on this colour.
    public var readableInk: ThemeRGB { contrast(with: .white) >= contrast(with: .black) ? .white : .black }

    /// WCAG contrast ratio between two colours, from 1 to 21.
    public func contrast(with other: ThemeRGB) -> Double {
        let a = relativeLuminance
        let b = other.relativeLuminance
        return (max(a, b) + 0.05) / (min(a, b) + 0.05)
    }
}

/// One appearance (dark or light) of a theme. Since Quiet pilot step 2 every surface is set;
/// a nil surface would still mean "use the standard macOS colour".
public struct ThemeSurfaces: Equatable, Sendable {
    public let windowBackground: ThemeRGB?
    public let cardBackground: ThemeRGB?
    public let border: ThemeRGB?
    public let accent: ThemeRGB
    public let secondaryText: ThemeRGB
}

/// DocShot's interface colour themes (plan section 7, C0.7; Quiet pilot step 2, 24 November
/// 2026). Every theme uses Quiet's neutrals; a theme is only an accent. A theme changes only
/// DocShot's own interface; annotation colours, captures, exports, the DocShot mark and media
/// backdrops never change.
public enum ColorTheme: String, CaseIterable, Sendable, Identifiable {
    case ember
    /// Was "Graphite" until 24 November 2026; a saved "graphite" loads as Tide.
    case tide
    case slate
    case moss
    /// Hidden until the "in bloom" easter egg (27 November 2026). Quiet's rose.
    case rose
    /// Hidden until the "in bloom" easter egg. Quiet's lavender.
    case lavender

    public static let defaultTheme: ColorTheme = .ember

    public var id: String { rawValue }

    /// Rose and Lavender are shown only once the easter egg has unlocked them.
    public var isHidden: Bool { self == .rose || self == .lavender }

    /// The themes Settings offers.
    public static func choices(includingHidden: Bool) -> [ColorTheme] {
        allCases.filter { includingHidden || !$0.isHidden }
    }

    public var displayName: String {
        switch self {
        case .ember: return "Ember"
        case .tide: return "Tide"
        case .slate: return "Slate"
        case .moss: return "Moss"
        case .rose: return "Rose"
        case .lavender: return "Lavender"
        }
    }

    public var summary: String {
        switch self {
        case .ember: return "Default, orange accent"
        case .tide: return "Teal accent"
        case .slate: return "Blue accent"
        case .moss: return "Green accent"
        case .rose: return "Pink accent"
        case .lavender: return "Soft violet accent"
        }
    }

    /// The theme's Quiet accent (the skin).
    public var quietAccent: QuietPair {
        switch self {
        case .ember: return QuietTokens.ember
        case .tide: return QuietTokens.tide
        case .slate: return QuietTokens.sky
        case .moss: return QuietTokens.moss
        case .rose: return QuietTokens.rose
        case .lavender: return QuietTokens.lavender
        }
    }

    public var quietAccentSoft: QuietPair {
        switch self {
        case .ember: return QuietTokens.emberSoft
        case .tide: return QuietTokens.tideSoft
        case .slate: return QuietTokens.skySoft
        case .moss: return QuietTokens.mossSoft
        case .rose: return QuietTokens.roseSoft
        case .lavender: return QuietTokens.lavenderSoft
        }
    }

    public var dark: ThemeSurfaces { surfaces(isDark: true) }
    public var light: ThemeSurfaces { surfaces(isDark: false) }

    /// Quiet's neutrals with this theme's accent. Borders are `line-strong` laid over the canvas,
    /// so they stay opaque like the old theme borders.
    public func surfaces(isDark: Bool) -> ThemeSurfaces {
        let canvas = QuietTokens.canvas.value(isDark: isDark)
        return ThemeSurfaces(
            windowBackground: ThemeRGB(quietRGBA: canvas),
            cardBackground: ThemeRGB(quietRGBA: QuietTokens.surface.value(isDark: isDark)),
            border: ThemeRGB(quietRGBA: QuietTokens.lineStrong.value(isDark: isDark), over: canvas),
            accent: ThemeRGB(quietRGBA: quietAccent.value(isDark: isDark)),
            secondaryText: ThemeRGB(quietRGBA: QuietTokens.inkMuted.value(isDark: isDark))
        )
    }
}

/// Light or dark, for every DocShot window at once.
public enum AppearanceChoice: String, CaseIterable, Sendable, Identifiable {
    /// The same as macOS.
    case system
    case light
    case dark

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .system: return "System"
        case .light: return "Light"
        case .dark: return "Dark"
        }
    }
}

/// The accent in use: a theme's, or any colour someone chose. A theme's accents are tuned for
/// each appearance; a chosen colour is used as it is, so what goes on it or stands beside it is
/// worked out here. Values are 0xRRGGBBAA, like Quiet's tokens.
public struct AccentChoice: Equatable, Sendable {
    public var theme: ColorTheme
    /// In place of the theme's accent. Nil while a theme is chosen.
    public var custom: ThemeRGB?

    /// What the custom colour is until someone picks another.
    public static let firstCustom = ThemeRGB(0x1AA7FF)

    public init(theme: ColorTheme, custom: ThemeRGB? = nil) {
        self.theme = theme
        self.custom = custom
    }

    public func accent(isDark: Bool) -> UInt32 {
        custom?.quietRGBA ?? theme.quietAccent.value(isDark: isDark)
    }

    /// The accent as a tint behind what is pointed at.
    public func soft(isDark: Bool) -> UInt32 {
        guard let custom else { return theme.quietAccentSoft.value(isDark: isDark) }
        return custom.hex << 8 | (isDark ? 0x29 : 0x1F)
    }

    /// Text and icons on the accent.
    public func onAccent(isDark: Bool) -> UInt32 {
        custom?.readableInk.quietRGBA ?? QuietTokens.onAccent.value(isDark: isDark)
    }

    /// The accent as text on a window. Plain ink when a chosen colour would be hard to read.
    public func text(isDark: Bool) -> UInt32 {
        let canvas = ThemeRGB(quietRGBA: QuietTokens.canvas.value(isDark: isDark))
        guard let custom, custom.contrast(with: canvas) < 4.5 else { return accent(isDark: isDark) }
        return QuietTokens.ink.value(isDark: isDark)
    }

    /// The edge of whatever is chosen. Neutral when a chosen colour would vanish into the panel,
    /// such as white in the light appearance.
    public func edge(isDark: Bool) -> UInt32 {
        let surface = ThemeRGB(quietRGBA: QuietTokens.surface.value(isDark: isDark))
        guard let custom, custom.contrast(with: surface) < 1.5 else { return accent(isDark: isDark) }
        return QuietTokens.controlEdge.value(isDark: isDark)
    }
}

extension ThemeRGB {
    /// This colour as an opaque Quiet value (0xRRGGBBAA).
    public var quietRGBA: UInt32 { hex << 8 | 0xFF }

    /// The nearest 8-bit colour to one from the colour picker.
    public init(_ colour: CodableColor) {
        func byte(_ part: Double) -> UInt32 { UInt32((min(max(part, 0), 1) * 255).rounded()) }
        self.init(byte(colour.red) << 16 | byte(colour.green) << 8 | byte(colour.blue))
    }

    public var colour: CodableColor { CodableColor(red: red, green: green, blue: blue) }

    /// An opaque Quiet colour (0xRRGGBBAA).
    public init(quietRGBA value: UInt32) {
        self.init(value >> 8)
    }

    /// A Quiet colour with alpha (0xRRGGBBAA) laid over an opaque one.
    public init(quietRGBA value: UInt32, over base: UInt32) {
        let alpha = Double(value & 0xFF) / 255
        func channel(_ shift: UInt32) -> UInt32 {
            let top = Double((value >> (shift + 8)) & 0xFF)
            let bottom = Double((base >> (shift + 8)) & 0xFF)
            return UInt32((top * alpha + bottom * (1 - alpha)).rounded())
        }
        self.init((channel(16) << 16) | (channel(8) << 8) | channel(0))
    }
}

/// Saves the chosen theme in preferences. The defaults are injectable so tests use a scratch
/// suite, never `com.docshot.app`.
public struct ColorThemeStore: @unchecked Sendable {
    public static let key = "DocShotColorTheme"
    /// Set once the "in bloom" easter egg has unlocked Rose and Lavender.
    public static let hiddenThemesKey = "DocShotHiddenThemesUnlocked"
    /// The colour someone chose, as #RRGGBB. Kept while a theme is in use, to come back to.
    public static let customAccentKey = "DocShotCustomAccent"
    /// The custom colour is in use, in place of the theme's accent.
    public static let usesCustomAccentKey = "DocShotUsesCustomAccent"
    public static let appearanceKey = "DocShotAppearance"

    private let defaults: UserDefaults

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    /// The saved theme, or the default when nothing is saved or the value is unknown. A saved
    /// "graphite" (the name until 24 November 2026) is Tide.
    public func load() -> ColorTheme {
        guard let raw = defaults.string(forKey: Self.key) else { return .defaultTheme }
        if raw == "graphite" { return .tide }
        return ColorTheme(rawValue: raw) ?? .defaultTheme
    }

    /// Choosing a theme puts the custom colour aside.
    public func save(_ theme: ColorTheme) {
        defaults.set(theme.rawValue, forKey: Self.key)
        defaults.set(false, forKey: Self.usesCustomAccentKey)
    }

    /// The colour last chosen, whether or not it is in use. Nil for none, or for damage.
    public func customAccent() -> ThemeRGB? {
        defaults.string(forKey: Self.customAccentKey).flatMap { CodableColor(hex: $0) }.map { ThemeRGB($0) }
    }

    /// The accent to use now.
    public func accentChoice() -> AccentChoice {
        let usesCustom = defaults.bool(forKey: Self.usesCustomAccentKey)
        return AccentChoice(theme: load(), custom: usesCustom ? customAccent() : nil)
    }

    public func save(customAccent: ThemeRGB) {
        defaults.set(customAccent.colour.hexString, forKey: Self.customAccentKey)
        defaults.set(true, forKey: Self.usesCustomAccentKey)
    }

    /// Light or dark. What macOS does when nothing is saved, or the value is unknown.
    public func appearance() -> AppearanceChoice {
        defaults.string(forKey: Self.appearanceKey).flatMap { AppearanceChoice(rawValue: $0) } ?? .system
    }

    public func save(_ appearance: AppearanceChoice) {
        defaults.set(appearance.rawValue, forKey: Self.appearanceKey)
    }

    /// True once the hidden themes are unlocked, or when one of them is the saved theme.
    public func hiddenThemesUnlocked() -> Bool {
        defaults.bool(forKey: Self.hiddenThemesKey) || load().isHidden
    }

    public func unlockHiddenThemes() {
        defaults.set(true, forKey: Self.hiddenThemesKey)
    }
}
