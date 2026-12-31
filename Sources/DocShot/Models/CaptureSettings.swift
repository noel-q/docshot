import Foundation

/// How screenshots behave, from Settings › Capture and the capture screen's own menu. Read from
/// the preferences each time it is needed, so every place agrees.
public struct CaptureSettings: Equatable, Sendable {
    public enum Key {
        public static let copiesAutomatically = "DocShotCopyAutomatically"
        public static let keepsRegion = "DocShotKeepRegionOpen"
        public static let cardSeconds = "DocShotCardSeconds"
        public static let cardStays = "DocShotCardStays"
        public static let cardTakesKeyboard = "DocShotCardTakesKeyboard"
        static let style = "DocShotMarkStyle"
    }

    public static let cardSecondsRange = 2...60
    public static let defaultCardSeconds = 8

    /// Finishing a screenshot puts it on the clipboard. On unless the person turns it off; the
    /// Settings text and the README say so, because nothing else in DocShot copies by itself.
    public var copiesAutomatically = true
    /// Leaves the region open to adjust and draw on, instead of finishing when the button is
    /// let go.
    public var keepsRegion = false
    /// How long a preview card shows once the screenshot is safe somewhere.
    public var cardSeconds = defaultCardSeconds
    public var cardStays = false
    /// A new card has the keyboard at once, so its shortcuts work without the pointer. Off unless
    /// asked for, so typing or pasting straight after a capture goes to the app in use.
    public var cardTakesKeyboard = false

    public init() {}

    /// Anything missing or out of range takes its default.
    public init(defaults: UserDefaults) {
        copiesAutomatically = defaults.object(forKey: Key.copiesAutomatically) as? Bool ?? true
        keepsRegion = defaults.object(forKey: Key.keepsRegion) as? Bool ?? false
        cardStays = defaults.object(forKey: Key.cardStays) as? Bool ?? false
        cardTakesKeyboard = defaults.object(forKey: Key.cardTakesKeyboard) as? Bool ?? false
        if let seconds = defaults.object(forKey: Key.cardSeconds) as? Int, Self.cardSecondsRange.contains(seconds) {
            cardSeconds = seconds
        }
    }

    public static var current: CaptureSettings { CaptureSettings(defaults: .standard) }
}

extension MarkStyle {
    /// The options last used, for the next mark in any capture.
    public static func remembered(in defaults: UserDefaults = .standard) -> MarkStyle {
        guard let data = defaults.data(forKey: CaptureSettings.Key.style),
              let style = try? JSONDecoder().decode(MarkStyle.self, from: data) else { return MarkStyle() }
        return style
    }

    public func remember(in defaults: UserDefaults = .standard) {
        guard let data = try? JSONEncoder().encode(self) else { return }
        defaults.set(data, forKey: CaptureSettings.Key.style)
    }
}
