import AppKit

/// The optional sounds when a screenshot is taken or a recording begins. Both are off unless the
/// user turns them on in Settings. DocShot bundles its own six short sounds (synthesised for
/// DocShot, no third-party samples) in Resources/Sounds: three for screenshots, three for
/// recordings, each chosen in Settings › Capture.
public enum CaptureSound {
    /// Whether the screenshot sound plays. The key predates the recording sound, so it keeps its
    /// original name and meaning.
    public static let defaultsKey = "DocShotPlayCaptureSound"
    /// Which screenshot sound plays.
    public static let screenshotSoundKey = "DocShotScreenshotSound"
    /// Whether the recording sound plays.
    public static let recordingDefaultsKey = "DocShotPlayRecordingSound"
    /// Which recording sound plays.
    public static let recordingSoundKey = "DocShotRecordingSound"

    public static let screenshotSounds = ["Shutter", "Flick", "Curtain"]
    public static let recordingSounds = ["Rise", "Cue", "Reel"]
    public static let defaultScreenshotSound = "Shutter"
    public static let defaultRecordingSound = "Rise"
    public static var allSounds: [String] { screenshotSounds + recordingSounds }

    /// Off until the user turns it on: a missing key reads as false.
    public static func isEnabled(in defaults: UserDefaults = .standard) -> Bool {
        defaults.bool(forKey: defaultsKey)
    }

    /// Off until the user turns it on: a missing key reads as false.
    public static func isRecordingEnabled(in defaults: UserDefaults = .standard) -> Bool {
        defaults.bool(forKey: recordingDefaultsKey)
    }

    /// The chosen screenshot sound; a missing or unknown name falls back to the default.
    public static func screenshotSound(in defaults: UserDefaults = .standard) -> String {
        resolved(defaults.string(forKey: screenshotSoundKey), among: screenshotSounds, fallback: defaultScreenshotSound)
    }

    /// The chosen recording sound; a missing or unknown name falls back to the default.
    public static func recordingSound(in defaults: UserDefaults = .standard) -> String {
        resolved(defaults.string(forKey: recordingSoundKey), among: recordingSounds, fallback: defaultRecordingSound)
    }

    static func resolved(_ stored: String?, among names: [String], fallback: String) -> String {
        guard let stored, names.contains(stored) else { return fallback }
        return stored
    }

    /// The bundled file for a sound. Bundle.main serves the Xcode app; the bundle holding this
    /// code serves the hostless Xcode test bundle; Bundle.module serves `swift build`/`swift test`.
    public static func url(forSound name: String) -> URL? {
        var bundles = [Bundle.main, Bundle(for: BundleToken.self)]
        #if SWIFT_PACKAGE
        bundles.append(Bundle.module)
        #endif
        for bundle in bundles {
            if let url = bundle.url(forResource: name, withExtension: "wav")
                ?? bundle.url(forResource: name, withExtension: "wav", subdirectory: "Sounds") {
                return url
            }
        }
        return nil
    }

    /// A fresh NSSound for a bundled sound, or nil when the file cannot be found or read.
    public static func load(_ name: String) -> NSSound? {
        guard let url = url(forSound: name) else { return nil }
        return NSSound(contentsOf: url, byReference: true)
    }

    /// Loaded sounds, kept so each plays to the end and a repeat does not reread the file.
    @MainActor private static var cache: [String: NSSound] = [:]

    /// Plays a sound once, restarting it if it is still playing. Used for Settings previews too.
    @MainActor
    public static func play(_ name: String) {
        let sound: NSSound
        if let cached = cache[name] {
            sound = cached
        } else if let loaded = load(name) {
            cache[name] = loaded
            sound = loaded
        } else {
            return
        }
        if sound.isPlaying { sound.stop() }
        sound.play()
    }

    /// The screenshot sound, when the user has turned it on.
    @MainActor
    public static func playIfEnabled(defaults: UserDefaults = .standard) {
        guard isEnabled(in: defaults) else { return }
        play(screenshotSound(in: defaults))
    }

    /// The recording sound, when the user has turned it on. Called once the recording has begun.
    @MainActor
    public static func playRecordingIfEnabled(defaults: UserDefaults = .standard) {
        guard isRecordingEnabled(in: defaults) else { return }
        play(recordingSound(in: defaults))
    }
}

private final class BundleToken {}
