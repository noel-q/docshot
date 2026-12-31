import AppKit
import SwiftUI

public final class SelectionOverlayWindow: NSPanel {
    
    /// `staysOnItsSpace`: the screenshot selector shows a frozen picture of one Space, so it
    /// belongs to that Space and slides away with it on a swipe, like any window. The recording
    /// selector shows the live screen, so it follows the user to every Space.
    public init(contentRect: NSRect, screen: NSScreen, staysOnItsSpace: Bool = false) {
        super.init(
            contentRect: contentRect,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        self.setFrame(contentRect, display: true)
        
        self.level = .screenSaver
        self.backgroundColor = .clear
        self.isOpaque = false
        self.hasShadow = false
        self.ignoresMouseEvents = false
        self.acceptsMouseMovedEvents = true
        // DocShot is not the app in front while someone chooses a tool.
        self.allowsToolTipsWhenApplicationIsInactive = true
        self.collectionBehavior = staysOnItsSpace
            ? [.fullScreenAuxiliary, .stationary]
            : [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
    }
    
    override public var canBecomeKey: Bool {
        return true
    }
    
    override public var canBecomeMain: Bool {
        return true
    }
}

/// Hosts the selector's SwiftUI view and takes the first click. The selector opens over another
/// app's window from a global shortcut, so DocShot is not active; by default AppKit spends that
/// first mouse-down making the panel key and never delivers it, and the user has to click once
/// before a drag starts. Accepting it lets the first press start a region drag or pick a window.
public class FirstMouseHostingView<Content: View>: NSHostingView<Content> {
    override public func acceptsFirstMouse(for event: NSEvent?) -> Bool {
        true
    }
}
