import AppKit
import SwiftUI

@MainActor
public final class CaptureCoordinator: ObservableObject {
    public static let shared = CaptureCoordinator()
    
    /// A capture needs Escape, Cmd+C and the rest, so the preview cards let go of their keys while
    /// it lasts.
    @Published public private(set) var state: CaptureState = .idle {
        didSet { if state != oldValue { PreviewThumbnailController.shared.updateKeys() } }
    }
    @Published public var permissionDeniedReason: String?
    @Published public var errorMessage: String?
    
    /// The capture screen that is open, and the overlays that show it, one for each display.
    private var screen: CaptureScreenModel?
    private var overlayWindows: [SelectionOverlayWindow] = []
    private var overlayViews: [CaptureOverlayView] = []
    private var eligibleWindows: [WindowInfo] = []
    private var mouseMonitor: Any?
    private var keyMonitor: Any?

    /// This capture was started by "Screenshot and copy", which copies whatever the settings say.
    private var alwaysCopies = false
    /// The last drawings, from a finished or a cancelled capture, for bringing back onto a new
    /// one. In memory only.
    private var lastMarks: [AnnotationItem] = []
    /// The card whose capture is open again. It comes back if that is cancelled.
    private var reopened: PreviewCard?

    /// Identifies one selection session. Bumped on cancel so snapshot results that arrive late
    /// cannot reopen or update a selection the user already dismissed.
    private var selectionGeneration = 0
    private var isRefreshingSnapshots = false
    /// A Space change arrived while a refresh was running: refresh once more when it ends.
    private var needsRefreshAgain = false
    private let spaceObserver = SpaceChangeObserver()
    private let screenObserver = ScreenParametersObserver()

    /// The primary display's height, which every Cocoa to Core Graphics flip in the selector
    /// uses. Read again when the session opens its overlays and when the display layout changes.
    private var primaryScreenHeight: CGFloat = 0
    /// The display frames the open overlays were made for, to tell a real layout change from a
    /// screen-parameters notification that changed nothing the selector depends on.
    private var overlayScreenFrames: [CGRect] = []

    /// The app that was frontmost when the capture was requested. The preview thumbnail hands
    /// focus back to it after anything that brings DocShot forward.
    private var focusReturnApp: NSRunningApplication?

    /// Owns the temporary global Escape registration used while a snapshot is pending.
    /// Injectable so the lifecycle can be tested without registering a real system hotkey.
    public var escapeSession = PendingEscapeSession(handler: HotkeyService.shared)
    
    private init() {
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleAppDidBecomeActive),
            name: NSApplication.didBecomeActiveNotification,
            object: nil
        )
    }
    
    @objc private func handleAppDidBecomeActive() {
        Task { @MainActor in
            let hasAccess = PermissionService.shared.hasScreenCaptureAccess()
            if self.state == .permissionRequired {
                if hasAccess {
                    self.state = self.restingState
                    self.permissionDeniedReason = nil
                    PermissionWindowController.shared.closePermissionAlert()
                } else {
                    self.state = self.restingState
                    self.permissionDeniedReason = nil
                }
            }
        }
    }
    
    /// What the state goes back to when a capture ends: an editor left open is still open.
    private var restingState: CaptureState {
        EditorWindowController.shared.currentWindow == nil ? .idle : .editing
    }

    /// Starts a screenshot. Nothing has to be closed first: earlier preview cards and an open
    /// editor stay as they are behind the capture screen, so nothing can be lost.
    /// - Parameter alwaysCopies: copy the result even when automatic copying is off.
    public func startCapture(alwaysCopies: Bool = false) {
        switch state {
        case .idle, .cancelled, .editing:
            // A press that only beeps must not touch the recorded app either.
            guard NSApp.modalWindow == nil, !PreviewThumbnailController.shared.isBusy else {
                NSSound.beep()
                return
            }
            self.alwaysCopies = alwaysCopies
            recordFocusReturnApp()
            beginCaptureRequest()
        case .permissionRequired, .selecting, .capturing:
            return
        }
    }

    /// Opens a finished capture's frozen screen again, with every mark and its undo history, to
    /// choose the region again. False when that can't be done now.
    func recapture(_ card: PreviewCard) -> Bool {
        guard let source = card.capture.source, let primaryHeight = DisplayGeometry.primaryScreenHeight(),
              state == .idle || state == .cancelled || state == .editing,
              !RecordingCoordinator.shared.state.isActive,
              source.frozen.displays == DisplaySnapshotService.descriptorsForConnectedScreens() else { return false }
        alwaysCopies = false
        recordFocusReturnApp()
        reopened = card
        eligibleWindows = source.windows
        primaryScreenHeight = primaryHeight
        selectionGeneration += 1
        state = .selecting
        openScreen(source.frozen)
        screen?.perform { $0.resume(source.history) }
        setupMonitors()
        presentOverlays()
        return true
    }

    private func beginCaptureRequest() {
        state = .capturing
        Task { [weak self] in
            guard let self else { return }

            // Prefer the ScreenCaptureKit probe to the legacy Core Graphics
            // preflight. The probe performs no persisted capture; it only
            // validates the API that will perform the selected capture.
            let coreGraphicsAccess = PermissionService.shared.hasScreenCaptureAccess()
            let screenCaptureKitAccess = coreGraphicsAccess
                ? true
                : await PermissionService.shared.canCaptureWithScreenCaptureKit()
            if screenCaptureKitAccess {
                await self.beginSelection()
                return
            }

            PermissionService.shared.requestScreenCaptureAccess()
            if await PermissionService.shared.canCaptureWithScreenCaptureKit() {
                await self.beginSelection()
            } else {
                self.showPermissionRequired()
            }
        }
    }

    /// Nil when DocShot itself is in front (Settings or the editor open, say): then there is
    /// no other app to hand focus back to, and an older one must not be reused.
    private func recordFocusReturnApp() {
        let frontmost = NSWorkspace.shared.frontmostApplication
        focusReturnApp = frontmost?.processIdentifier == ProcessInfo.processInfo.processIdentifier
            ? nil
            : frontmost
    }

    private func showPermissionRequired() {
        self.state = .permissionRequired
        self.permissionDeniedReason = "DocShot requires Screen Recording permission to select windows or screen regions. Please grant access in System Settings."
        PermissionWindowController.shared.showPermissionAlert(onDismiss: { [weak self] in
            guard let self else { return }
            self.state = self.restingState
            self.permissionDeniedReason = nil
        })
    }

    private func beginSelection() async {
        // 1. Discover eligible windows
        self.eligibleWindows = WindowDiscoveryService.shared.getEligibleWindows()
        self.state = .selecting

        guard let primaryHeight = DisplayGeometry.primaryScreenHeight() else {
            self.state = restingState
            return
        }
        primaryScreenHeight = primaryHeight

        selectionGeneration += 1
        let generation = selectionGeneration

        // 2. Monitors go up before the snapshot so Escape can cancel while it is still pending.
        //    A local monitor only sees events routed to DocShot, so Escape is *also* registered
        //    as a temporary global hotkey: until the overlay exists there is no DocShot window
        //    to receive the key. It is released below on every path.
        setupMonitors()
        let escapeToken = escapeSession.begin { [weak self] in
            self?.cancelCapture()
        }
        defer { escapeSession.end(token: escapeToken) }

        // 3. Freeze every display *before* creating any overlay: this picture is what the
        //    capture screen shows, and what the screenshot is cut from.
        await DisplaySnapshotService.shared.captureSnapshots(
            for: DisplaySnapshotService.descriptorsForConnectedScreens()
        )

        // 4. If the user cancelled while the snapshot was in flight, stay cancelled.
        guard generation == selectionGeneration, state == .selecting else {
            DisplaySnapshotService.shared.cancelPending()
            return
        }

        // 5. The user switched Space while the picture was taken: take it again on the new one.
        while needsRefreshAgain {
            needsRefreshAgain = false
            await DisplaySnapshotService.shared.captureSnapshots(
                for: DisplaySnapshotService.descriptorsForConnectedScreens()
            )
            guard generation == selectionGeneration, state == .selecting else {
                DisplaySnapshotService.shared.cancelPending()
                return
            }
            eligibleWindows = WindowDiscoveryService.shared.getEligibleWindows()
        }

        // 6. Only now do overlays exist. Windows and the display layout are read again first:
        //    either can change while the picture is taken, and the highlight must match them.
        guard let currentHeight = DisplayGeometry.primaryScreenHeight() else {
            cancelCapture()
            return
        }
        primaryScreenHeight = currentHeight
        eligibleWindows = WindowDiscoveryService.shared.getEligibleWindows()
        openScreen(frozenNow())
        presentOverlays()
    }

    /// The displays as they were just frozen. One that could not be is missing from it: the
    /// live screen shows through there, and a region on it is captured live.
    private func frozenNow() -> FrozenDesktop {
        FrozenDesktop(
            displays: DisplaySnapshotService.descriptorsForConnectedScreens(),
            snapshots: DisplaySnapshotService.shared.snapshots
        )
    }

    private func openScreen(_ frozen: FrozenDesktop) {
        let pointer = DisplayGeometry.cocoaToCGPoint(NSEvent.mouseLocation, mainScreenHeight: primaryScreenHeight)
        let session = CaptureSession(
            setup: CaptureScreenModel.setup(frozen, windows: eligibleWindows),
            pointer: frozen.point(fromGlobal: pointer),
            keepsRegion: CaptureSettings.current.keepsRegion,
            style: .remembered(),
            previous: lastMarks,
            keys: KeySettings.shared.map
        )
        let model = CaptureScreenModel(session: session, frozen: frozen, windows: eligibleWindows)
        model.redraw = { [weak self] in self?.overlayViews.forEach { $0.refresh() } }
        model.ended = { [weak self] outcome in self?.screenEnded(outcome) }
        model.typedText = { [weak self] in self?.overlayViews.compactMap { $0.typedText }.first }
        model.retake = { [weak self] in self?.refreshSnapshots() }
        screen = model
    }

    /// `markReady` false leaves the snapshot service told that no overlay is up, so a picture
    /// can still be taken after the selector appears. DocShot's windows are excluded from that
    /// picture, so the selector's dimming is never in it.
    private func presentOverlays(fadeIn: Bool = false, markReady: Bool = true) {
        guard let model = screen else { return }
        var newOverlays: [SelectionOverlayWindow] = []
        overlayViews.removeAll()
        let fades = fadeIn && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion

        overlayScreenFrames = NSScreen.screens.map(\.frame)
        for screen in NSScreen.screens {
            let overlay = SelectionOverlayWindow(contentRect: screen.frame, screen: screen, staysOnItsSpace: true)

            let view = CaptureOverlayView(
                model: model,
                displayFrame: DisplayGeometry.cocoaToCGRect(screen.frame, mainScreenHeight: primaryScreenHeight),
                primaryHeight: primaryScreenHeight
            )
            overlay.contentView = view
            overlayViews.append(view)
            if fades { overlay.alphaValue = 0 }
            overlay.makeKeyAndOrderFront(nil)
            newOverlays.append(overlay)
        }

        self.overlayWindows = newOverlays
        // Keys go to the display the pointer is on.
        (newOverlays.first { $0.frame.contains(NSEvent.mouseLocation) } ?? newOverlays.first)?.makeKey()
        if markReady {
            DisplaySnapshotService.shared.setSelectionOverlayVisible(true)
        }

        if fades {
            NSAnimationContext.runAnimationGroup { context in
                context.duration = QuietTokens.durFast
                context.timingFunction = Quiet.Motion.easeOutCurve
                for overlay in newOverlays { overlay.animator().alphaValue = 1 }
            }
        }
    }

    /// Freezes every display again without ending the selection session, for when the screen has
    /// changed since the overlay opened (Cmd+R). Marks stay. Overlays are hidden for the duration
    /// so the refreshed snapshot cannot contain them.
    private func refreshSnapshots() {
        guard state == .selecting, !overlayWindows.isEmpty, !isRefreshingSnapshots else { return }
        screen?.endTyping()

        isRefreshingSnapshots = true
        let generation = selectionGeneration

        for overlay in overlayWindows {
            overlay.orderOut(nil)
        }
        DisplaySnapshotService.shared.setSelectionOverlayVisible(false)

        Task { [weak self] in
            guard let self else { return }

            // Overlays are hidden for the re-capture, so Escape again needs a global route.
            let escapeToken = self.escapeSession.begin { [weak self] in
                self?.cancelCapture()
            }
            defer { self.escapeSession.end(token: escapeToken) }

            CATransaction.flush()
            try? await Task.sleep(nanoseconds: 50_000_000)

            await DisplaySnapshotService.shared.captureSnapshots(
                for: DisplaySnapshotService.descriptorsForConnectedScreens()
            )

            self.isRefreshingSnapshots = false

            guard generation == self.selectionGeneration, self.state == .selecting else {
                self.needsRefreshAgain = false
                DisplaySnapshotService.shared.cancelPending()
                return
            }

            // The windows may have changed too (another Space is in front), so the highlight
            // and the window capture must use the new list, not the one from the first press.
            self.eligibleWindows = WindowDiscoveryService.shared.getEligibleWindows()
            self.showFrozenAgain()

            if self.needsRefreshAgain {
                // The Space changed while this picture was taken: move to the new Space.
                self.needsRefreshAgain = false
                self.handleSpaceChange()
                return
            }

            for overlay in self.overlayWindows {
                overlay.makeKeyAndOrderFront(nil)
            }
            DisplaySnapshotService.shared.setSelectionOverlayVisible(true)
        }
    }

    /// Gives the open capture screen the picture just taken.
    private func showFrozenAgain() {
        screen?.refreeze(frozenNow(), windows: eligibleWindows)
        overlayViews.forEach { $0.showPicture() }
    }

    /// The user moved to another Space while the selector was open. The old selector stays on
    /// the Space it opened on (it slid away with it), so nothing is hidden or reshown on screen:
    /// read the new Space's windows, fade a new selector in, then take its picture. Marks stay.
    private func handleSpaceChange() {
        guard state == .selecting else { return }
        // A finished capture opened again is of the Space it was taken on: go back to its card.
        if reopened != nil { return cancelCapture() }
        if isRefreshingSnapshots || overlayWindows.isEmpty {
            // Still taking a picture (the first one, or a refresh): take another after it.
            needsRefreshAgain = true
            return
        }
        screen?.endTyping()
        isRefreshingSnapshots = true
        let generation = selectionGeneration

        for overlay in overlayWindows {
            overlay.orderOut(nil)
            overlay.close()
        }
        overlayWindows.removeAll()
        overlayViews.removeAll()
        DisplaySnapshotService.shared.setSelectionOverlayVisible(false)
        DisplaySnapshotService.shared.releaseSnapshots()

        // The new selector appears at once over the live screen, with the new Space's windows,
        // and the frozen picture follows.
        eligibleWindows = WindowDiscoveryService.shared.getEligibleWindows()
        screen?.refreeze(frozenNow(), windows: eligibleWindows)
        presentOverlays(fadeIn: true, markReady: false)

        Task { [weak self] in
            guard let self else { return }
            await DisplaySnapshotService.shared.captureSnapshots(
                for: DisplaySnapshotService.descriptorsForConnectedScreens()
            )
            self.isRefreshingSnapshots = false

            guard generation == self.selectionGeneration, self.state == .selecting else {
                self.needsRefreshAgain = false
                DisplaySnapshotService.shared.cancelPending()
                return
            }
            self.showFrozenAgain()
            DisplaySnapshotService.shared.setSelectionOverlayVisible(true)

            if self.needsRefreshAgain {
                // The Space changed again while this picture was taken.
                self.needsRefreshAgain = false
                self.handleSpaceChange()
            }
        }
    }

    /// A display was added, removed, moved or resized while the selector was open. The overlays
    /// were sized for the old layout and the flip height may have changed, so rebuild the
    /// selector the same way a Space change does: new overlays, new window list, new picture.
    private func handleScreenParametersChange() {
        guard state == .selecting else { return }
        let frames = NSScreen.screens.map(\.frame)
        guard let height = DisplayGeometry.primaryScreenHeight(screenFrames: frames) else {
            cancelCapture()
            return
        }
        // The notification also arrives for changes that move nothing (a colour profile, the
        // Dock). Rebuilding then would throw away a region drag in progress, so skip it.
        if !overlayWindows.isEmpty, !DisplayGeometry.displayLayoutChanged(
            from: overlayScreenFrames, primaryHeight: primaryScreenHeight,
            to: frames, primaryHeight: height
        ) {
            return
        }
        primaryScreenHeight = height
        handleSpaceChange()
    }

    public func cancelCapture() {
        // Invalidate first: a snapshot still in flight must not reopen the selection UI.
        selectionGeneration += 1
        isRefreshingSnapshots = false
        escapeSession.endAll()
        DisplaySnapshotService.shared.cancelPending()
        rememberDrawings()

        closeOverlays()
        removeMonitors()
        self.state = restingState

        // The capture that was opened again is still there, as it was.
        let card = reopened
        reopened = nil
        card?.show()
    }

    /// Keeps the options and the drawings for the next capture, however this one ended.
    private func rememberDrawings() {
        guard let session = screen?.session else { return }
        session.style.remember()
        if !session.marks.isEmpty { lastMarks = session.marks }
    }

    private func screenEnded(_ outcome: CaptureSession.Outcome) {
        switch outcome {
        case .cancelled:
            cancelCapture()
        case .done(let how, let region, let window):
            finishSelection(how, region: region, window: window)
        }
    }

    public func closeOverlays() {
        for overlay in overlayWindows {
            overlay.orderOut(nil)
            overlay.close()
        }
        overlayWindows.removeAll()
        overlayViews.removeAll()
        screen = nil
        removeMonitors()
        escapeSession.endAll()

        // The service lets go of its snapshots; a preview card may still hold them.
        DisplaySnapshotService.shared.setSelectionOverlayVisible(false)
        DisplaySnapshotService.shared.releaseSnapshots()
    }
    
    private func setupMonitors() {
        removeMonitors()
        
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .keyUp]) { [weak self] event in
            guard let self else { return event }
            guard let screen = self.screen else {
                // The picture is still being taken.
                if event.type == .keyDown, event.keyCode == 53 { self.cancelCapture() }
                return event.keyCode == 53 ? nil : event
            }
            if event.type == .keyUp {
                screen.keyUp(event)
                return event
            }
            if event.window?.firstResponder is NSText {
                // A text field owns the keyboard, but the text size keys work while typing.
                if screen.session.typingAt != nil, let chord = KeyLayout.chord(of: event),
                   let larger = EditorKeyCommand.textSizeStep(chord, isEditingText: true, keys: screen.session.keys) {
                    screen.perform { $0.stepTextSize(larger: larger) }
                    return nil
                }
                return event
            }
            // An unknown key is swallowed too: passing it on would only beep.
            _ = screen.keyDown(event)
            return nil
        }

        spaceObserver.start { [weak self] in
            self?.handleSpaceChange()
        }

        screenObserver.start { [weak self] in
            self?.handleScreenParametersChange()
        }

        // Drags arrive at the view that was pressed; this follows the pointer between presses.
        mouseMonitor = NSEvent.addLocalMonitorForEvents(matching: [.mouseMoved]) { [weak self] event in
            guard let self, self.state == .selecting, let screen = self.screen else { return event }
            let point = DisplayGeometry.cocoaToCGPoint(NSEvent.mouseLocation, mainScreenHeight: self.primaryScreenHeight)
            self.overlayViews.forEach { $0.pointerMoved(to: point) }
            screen.pointerMoved(toGlobal: point, flags: event.modifierFlags)
            return event
        }
    }
    
    private func removeMonitors() {
        spaceObserver.stop()
        screenObserver.stop()
        needsRefreshAgain = false
        if let monitor = mouseMonitor {
            NSEvent.removeMonitor(monitor)
            mouseMonitor = nil
        }
        if let monitor = keyMonitor {
            NSEvent.removeMonitor(monitor)
            keyMonitor = nil
        }
    }
    
    /// Turns the chosen region into a screenshot.
    ///
    /// A clicked window with nothing drawn is captured on its own, as before: whole, without
    /// whatever overlaps it. Everything else is cut from the frozen picture, so it is exactly
    /// what was on screen.
    private func finishSelection(_ how: CaptureFinish, region: CGRect, window index: Int?) {
        guard let screen else { return }
        rememberDrawings()
        let session = screen.session, frozen = screen.frozen
        let source = CapturedScreenshot.Source(frozen: frozen, windows: eligibleWindows, history: session.history)
        let window = session.marks.isEmpty ? index.flatMap { screen.window(at: $0) } : nil
        let cutout = window == nil ? frozen.cutout(region) : nil
        let globalRegion = frozen.globalRect(from: region)
        state = .capturing
        closeOverlays()

        func deliver(_ image: CGImage, factor: CGFloat) {
            let history = session.history.moved(by: CGSize(width: -region.minX, height: -region.minY), scaledBy: factor)
            presentCapture(image, history: history, source: source, how: how, capturedRect: globalRegion)
        }
        if let cutout { return deliver(cutout.image, factor: cutout.factor) }

        Task {
            CATransaction.flush()
            try? await Task.sleep(nanoseconds: 50_000_000)
            do {
                let image: CGImage
                if let window {
                    image = try await ScreenCaptureService.shared.captureWindow(windowID: window.id, boundsInCG: window.boundsInCG)
                } else {
                    // Part of the region was on a display that could not be frozen.
                    image = try await ScreenCaptureService.shared.captureRegion(globalRegion)
                }
                deliver(image, factor: CGFloat(image.width) / region.width)
            } catch {
                self.handleCaptureError("Failed to capture \(window == nil ? "region" : "window"): \(error.localizedDescription)")
            }
        }
    }
    
    private func handleCaptureError(_ message: String) {
        self.errorMessage = message
        self.state = restingState
        let card = reopened
        reopened = nil
        
        let alert = NSAlert()
        alert.alertStyle = .critical
        alert.messageText = "Screen Capture Failed"
        alert.informativeText = message
        alert.addButton(withTitle: "OK")
        alert.runModal()
        // After the alert, which would take the keyboard from it.
        card?.show()
    }
    
    /// A finished screenshot goes to a preview card, or straight to the editor when it was asked
    /// for. The capture is then over: another can start while its card is still up.
    private func presentCapture(
        _ image: CGImage, history: MarkHistory, source: CapturedScreenshot.Source, how: CaptureFinish, capturedRect: CGRect
    ) {
        self.state = restingState
        // Screenshots only: recordings never reach this point.
        CaptureSound.playIfEnabled()
        // Captures (C4): the clean picture and its marks are kept while history is on.
        let marks = history.marks
        let recording = Task { @MainActor () -> UUID? in
            let id = await ClipboardHistoryController.shared.recordScreenshot(image)
            if let id, !marks.isEmpty {
                ClipboardHistoryController.shared.updateCaptureState(id, CaptureEditorState(annotations: marks))
            }
            return id
        }
        let cocoaRect = DisplayGeometry.cgToCocoaRect(capturedRect, mainScreenHeight: primaryScreenHeight)
        let centre = CGPoint(x: cocoaRect.midX, y: cocoaRect.midY)
        let capture = CapturedScreenshot(
            image: image, history: history, source: source,
            screen: NSScreen.screens.first { $0.frame.contains(centre) } ?? NSScreen.main,
            focusReturnApp: focusReturnApp, recording: recording
        )
        // The new capture takes the place of the one that was opened again.
        let old = reopened
        reopened = nil
        old?.close()
        let copies = how == .copy || (how == .shortcut && (alwaysCopies || CaptureSettings.current.copiesAutomatically))
        PreviewThumbnailController.shared.present(capture, how: how, copies: copies)
    }

    /// The editor opened on a capture. Recording waits until it closes.
    func editorDidOpen() {
        if state == .idle || state == .cancelled { state = .editing }
    }
    
    public func finishEditing() {
        if state == .editing { state = .idle }
    }

    /// A screenshot reopened from Captures. False while a capture or recording is under way, or
    /// while the editor is open on another.
    public func beginReopenedEditing() -> Bool {
        guard state == .idle || state == .cancelled,
              !RecordingCoordinator.shared.state.isActive else { return false }
        state = .editing
        return true
    }
}
