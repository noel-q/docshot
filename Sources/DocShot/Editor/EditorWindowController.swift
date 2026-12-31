import SwiftUI
import AppKit

@MainActor
public final class EditorWindowController: NSObject, NSWindowDelegate {
    public static let shared = EditorWindowController()
    
    public private(set) var currentWindow: NSWindow?
    private var viewModel: EditorViewModel?
    private var isClosing = false
    /// Storing this screenshot in Captures, when it came straight from a capture; its value is
    /// the entry's id, so the marks always go to that entry.
    private var recording: Task<UUID?, Never>?
    /// The app that was in use when the editor opened, or the last one used since. It gets focus
    /// back when the editor closes. Nil for an editor that was not opened from a capture.
    private var focusReturnApp: NSRunningApplication?
    
    private override init() {
        super.init()
        NSWorkspace.shared.notificationCenter.addObserver(
            self, selector: #selector(appCameForward), name: NSWorkspace.didActivateApplicationNotification, object: nil
        )
    }

    @objc private func appCameForward() {
        guard focusReturnApp != nil, let app = NSWorkspace.shared.frontmostApplication,
              app.processIdentifier != ProcessInfo.processInfo.processIdentifier else { return }
        focusReturnApp = app
    }
    
    /// Whether another screenshot may take the editor's place. Asks only when that would lose
    /// marks that Captures is not keeping.
    func mayOpenAnother() -> Bool {
        guard currentWindow != nil, let viewModel else { return true }
        let isKept = viewModel.captureID != nil || ClipboardHistoryController.shared.keepsCaptures
        guard DiscardCapturePrompt.isNeeded(hasMarks: viewModel.hasMarks, isKept: isKept) else { return true }
        NSApp.activate(ignoringOtherApps: true)
        return DiscardCapturePrompt.opensNewScreenshot(DiscardCapturePrompt().makeAlert().runModal())
    }

    public func presentEditor(
        with baseImage: CGImage,
        captureID: UUID? = nil,
        state: CaptureEditorState? = nil,
        history: MarkHistory? = nil,
        recording: Task<UUID?, Never>? = nil,
        returningTo app: NSRunningApplication? = nil
    ) {
        // One opened from another editor goes back to where that one would have.
        let app = app ?? focusReturnApp
        // If an editor window is already open, close it cleanly first
        if currentWindow != nil {
            closeEditor(returnsFocus: false)
        }
        
        let vm = EditorViewModel(baseImage: baseImage, captureID: captureID, state: state, history: history, style: .remembered())
        self.viewModel = vm
        self.recording = recording
        self.focusReturnApp = app
        
        let editorView = EditorView(viewModel: vm) { [weak self] in
            self?.closeEditor()
        }
        
        let hostingView = NSHostingView(rootView: editorView)
        
        let imageWidth = CGFloat(baseImage.width)
        let imageHeight = CGFloat(baseImage.height)
        
        // Target screen bounds
        let screenFrame = NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1200, height: 800)
        let maxWidth = screenFrame.width * 0.85
        let maxHeight = screenFrame.height * 0.85
        
        let targetWidth = min(max(imageWidth + 40, 900), maxWidth)
        let targetHeight = min(max(imageHeight + 140, 580), maxHeight)
        
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: targetWidth, height: targetHeight),
            styleMask: [.titled, .closable, .resizable, .miniaturizable],
            backing: .buffered,
            defer: false
        )
        
        window.title = "DocShot Editor"
        // The title bar takes the toolbar's `surface`, so the two read as one bar.
        window.titlebarAppearsTransparent = true
        window.backgroundColor = NSColor(Quiet.surface)
        window.center()
        window.contentView = hostingView
        window.isReleasedWhenClosed = false
        window.delegate = self
        
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
        
        self.currentWindow = window
        CaptureCoordinator.shared.editorDidOpen()
    }
    
    public func closeEditor(returnsFocus: Bool = true) {
        guard !isClosing, let window = currentWindow else { return }
        isClosing = true
        
        window.delegate = nil
        window.orderOut(nil)
        window.close()

        // Captures keeps the marks, whichever way the editor closed (plan 4.5: Discard keeps
        // the capture in the cache while history is on).
        if let viewModel {
            // Words still being typed belong to the screenshot too.
            viewModel.commitTextEditing()
            viewModel.nextStyle.remember()
            let state = viewModel.captureState
            if let id = viewModel.captureID {
                ClipboardHistoryController.shared.updateCaptureState(id, state)
            } else if let recording {
                Task { @MainActor in
                    if let id = await recording.value {
                        ClipboardHistoryController.shared.updateCaptureState(id, state)
                    }
                }
            }
        }

        self.currentWindow = nil
        self.viewModel = nil
        self.recording = nil
        self.isClosing = false
        let app = focusReturnApp
        focusReturnApp = nil
        
        CaptureCoordinator.shared.finishEditing()

        // DocShot would otherwise stay in front with nothing to show.
        if returnsFocus, NSApp.isActive, !NSApp.hasWorkWindow, let app, !app.isTerminated { app.activate() }
    }
    
    #if DEBUG
    /// For the editor debug hooks only.
    var debugViewModel: EditorViewModel? { viewModel }
    #endif

    public func windowWillClose(_ notification: Notification) {
        closeEditor()
    }
}
