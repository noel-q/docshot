import AppKit

/// The "Discard current …?" prompt shown when a capture is requested while the last one is still
/// in the preview thumbnail or the editor.
///
/// Start New Capture is the first button, so Return chooses it: the user pressed the capture
/// shortcut, and Return carries that on. Cancel is the second button and takes Escape, which
/// leaves the open capture as it was.
public struct DiscardCapturePrompt: Equatable, Sendable {
    public static let startTitle = "Start New Capture"
    public static let cancelTitle = "Cancel"

    public let messageText: String
    public let informativeText: String

    public init(thumbnailShowing: Bool) {
        if thumbnailShowing {
            messageText = "Discard Current Screenshot?"
            informativeText = "Starting a new capture will discard the screenshot waiting in the DocShot preview."
        } else {
            messageText = "Discard Current Edits?"
            informativeText = "Starting a new capture will discard the screenshot and annotations currently open in DocShot."
        }
    }

    @MainActor
    public func makeAlert() -> NSAlert {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = messageText
        alert.informativeText = informativeText

        let start = alert.addButton(withTitle: Self.startTitle)
        start.keyEquivalent = "\r"
        let cancel = alert.addButton(withTitle: Self.cancelTitle)
        cancel.keyEquivalent = "\u{1b}"
        return alert
    }

    /// Whether the alert's answer was Start New Capture.
    public static func startsNewCapture(_ response: NSApplication.ModalResponse) -> Bool {
        response == .alertFirstButtonReturn
    }
}
