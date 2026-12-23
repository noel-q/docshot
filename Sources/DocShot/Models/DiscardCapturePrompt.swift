import AppKit

/// The "Discard current edits?" prompt, shown when opening a screenshot in the editor would close
/// another one with marks that are kept nowhere.
///
/// Starting a capture never asks: the editor and earlier preview cards stay open behind it.
///
/// Open New Screenshot is the first button, so Return chooses it: the person asked to edit it,
/// and Return carries that on. Cancel is the second button and takes Escape, which leaves the
/// editor as it was.
public struct DiscardCapturePrompt: Equatable, Sendable {
    public static let startTitle = "Open New Screenshot"
    public static let cancelTitle = "Cancel"

    public let messageText = "Discard Current Edits?"
    public let informativeText = "The editor will close the screenshot it has open. Captures isn’t keeping it, so its marks can’t be brought back."

    public init() {}

    /// Nothing is lost when there are no marks, or when Captures keeps them.
    public static func isNeeded(hasMarks: Bool, isKept: Bool) -> Bool { hasMarks && !isKept }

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

    /// Whether the alert's answer was Open New Screenshot.
    public static func opensNewScreenshot(_ response: NSApplication.ModalResponse) -> Bool {
        response == .alertFirstButtonReturn
    }
}
