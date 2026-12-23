import Testing
import AppKit
@testable import DocShot

@MainActor
@Suite("Discard capture prompt")
struct DiscardCapturePromptTests {
    @Test("Return opens the new screenshot and Escape cancels")
    func testKeys() {
        let alert = DiscardCapturePrompt().makeAlert()
        #expect(alert.buttons.map(\.title) == ["Open New Screenshot", "Cancel"])
        #expect(alert.buttons[0].keyEquivalent == "\r")
        #expect(alert.buttons[1].keyEquivalent == "\u{1b}")
    }

    @Test("Only the first button opens the new screenshot")
    func testResponseMapping() {
        #expect(DiscardCapturePrompt.opensNewScreenshot(.alertFirstButtonReturn))
        #expect(!DiscardCapturePrompt.opensNewScreenshot(.alertSecondButtonReturn))
        #expect(!DiscardCapturePrompt.opensNewScreenshot(.abort))
    }

    @Test("It asks only when marks would be lost")
    func testWhenNeeded() {
        #expect(DiscardCapturePrompt.isNeeded(hasMarks: true, isKept: false))
        #expect(!DiscardCapturePrompt.isNeeded(hasMarks: true, isKept: true))
        #expect(!DiscardCapturePrompt.isNeeded(hasMarks: false, isKept: false))
    }
}
