import Testing
import AppKit
@testable import DocShot

@Suite("Capture sound")
struct CaptureSoundTests {
    private func freshDefaults() -> UserDefaults {
        let name = "CaptureSoundTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        defaults.removePersistentDomain(forName: name)
        return defaults
    }

    @Test("The screenshot sound is off until the user turns it on")
    func testOffByDefault() {
        let defaults = freshDefaults()
        #expect(!CaptureSound.isEnabled(in: defaults))
        defaults.set(true, forKey: CaptureSound.defaultsKey)
        #expect(CaptureSound.isEnabled(in: defaults))
    }

    @Test("The recording sound is off until the user turns it on")
    func testRecordingOffByDefault() {
        let defaults = freshDefaults()
        #expect(!CaptureSound.isRecordingEnabled(in: defaults))
        defaults.set(true, forKey: CaptureSound.recordingDefaultsKey)
        #expect(CaptureSound.isRecordingEnabled(in: defaults))
    }

    @Test("The default sounds are Shutter for screenshots and Rise for recordings")
    func testDefaults() {
        let defaults = freshDefaults()
        #expect(CaptureSound.screenshotSound(in: defaults) == "Shutter")
        #expect(CaptureSound.recordingSound(in: defaults) == "Rise")
        #expect(CaptureSound.screenshotSounds == ["Shutter", "Flick", "Curtain"])
        #expect(CaptureSound.recordingSounds == ["Rise", "Cue", "Reel"])
    }

    @Test("A stored choice is kept")
    func testStoredChoice() {
        let defaults = freshDefaults()
        defaults.set("Curtain", forKey: CaptureSound.screenshotSoundKey)
        defaults.set("Reel", forKey: CaptureSound.recordingSoundKey)
        #expect(CaptureSound.screenshotSound(in: defaults) == "Curtain")
        #expect(CaptureSound.recordingSound(in: defaults) == "Reel")
    }

    @Test("An unknown or mismatched name falls back to the default")
    func testUnknownNameFallsBack() {
        let defaults = freshDefaults()
        defaults.set("Tink", forKey: CaptureSound.screenshotSoundKey)
        defaults.set("Shutter", forKey: CaptureSound.recordingSoundKey)
        #expect(CaptureSound.screenshotSound(in: defaults) == "Shutter")
        #expect(CaptureSound.recordingSound(in: defaults) == "Rise")
    }

    @Test("Each of the six bundled sounds loads", arguments: ["Shutter", "Flick", "Curtain", "Rise", "Cue", "Reel"])
    func testBundledSoundLoads(name: String) {
        #expect(CaptureSound.url(forSound: name) != nil)
        #expect(CaptureSound.load(name) != nil)
    }
}
