import Testing
import AppKit
@testable import DocShot

@MainActor
@Suite("Discard capture prompt")
struct DiscardCapturePromptTests {
    @Test("Return chooses Start New Capture and Escape cancels", arguments: [false, true])
    func testKeys(thumbnailShowing: Bool) {
        let alert = DiscardCapturePrompt(thumbnailShowing: thumbnailShowing).makeAlert()
        #expect(alert.buttons.map(\.title) == ["Start New Capture", "Cancel"])
        #expect(alert.buttons[0].keyEquivalent == "\r")
        #expect(alert.buttons[1].keyEquivalent == "\u{1b}")
    }

    @Test("Only the first button starts a new capture")
    func testResponseMapping() {
        #expect(DiscardCapturePrompt.startsNewCapture(.alertFirstButtonReturn))
        #expect(!DiscardCapturePrompt.startsNewCapture(.alertSecondButtonReturn))
        #expect(!DiscardCapturePrompt.startsNewCapture(.abort))
    }

    @Test("The wording follows what would be discarded")
    func testWording() {
        #expect(DiscardCapturePrompt(thumbnailShowing: true).messageText == "Discard Current Screenshot?")
        #expect(DiscardCapturePrompt(thumbnailShowing: false).messageText == "Discard Current Edits?")
    }
}
