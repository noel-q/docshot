import AppKit
import Combine
import SwiftUI

/// A finished screenshot, with all it takes to open it again. Held in memory only, while its
/// card is up.
struct CapturedScreenshot {
    /// The frozen screen it came from and everything drawn on it, in that screen's pixels.
    struct Source {
        let frozen: FrozenDesktop
        let windows: [WindowInfo]
        let history: MarkHistory
    }

    /// The clean picture; the marks are drawn over it each time it is copied or saved.
    let image: CGImage
    /// Everything drawn, in the picture's own pixels, with its undo history.
    let history: MarkHistory
    /// Nil for a picture that did not come from the capture screen.
    let source: Source?
    /// The display it came from; its card sits in that display's bottom-right corner.
    let screen: NSScreen?
    /// The app that was frontmost when the capture started. Focus goes back to it after
    /// anything that has to bring DocShot forward (the save panel, an error alert).
    let focusReturnApp: NSRunningApplication?
    /// Storing it in Captures; the value is its entry's id, nil when Captures keeps nothing.
    let recording: Task<UUID?, Never>?
}

/// A borderless panel that leaves the keyboard with the app the user was in; a card's own keys are
/// taken one by one (see `PreviewThumbnailController.updateKeys`). Only when the settings ask for it
/// is a card given the keyboard, and then without bringing DocShot forward, as the panel does not
/// activate it.
final class PreviewThumbnailPanel: NSPanel {
    /// True from when the card is given the keyboard until it loses it, so a later click on it
    /// never takes the keyboard.
    fileprivate var mayTakeKeyboard = false
    fileprivate var keyboardChanged: () -> Void = {}

    override var canBecomeKey: Bool { mayTakeKeyboard }
    override var canBecomeMain: Bool { false }

    override func becomeKey() {
        super.becomeKey()
        keyboardChanged()
    }

    override func resignKey() {
        super.resignKey()
        mayTakeKeyboard = false
        keyboardChanged()
    }
}

extension NSApplication {
    /// DocShot has a window open that someone may be working in, such as the editor or Settings.
    var hasWorkWindow: Bool { windows.contains { $0.isVisible && $0.canBecomeMain } }
}

/// A card's content. It takes the first click, as its window is never key, and says when the
/// pointer comes, moves and goes, whichever app is in front.
private final class PreviewCardHost: FirstMouseHostingView<AnyView> {
    /// Tells this view's own tracking from SwiftUI's, which also reports to the view.
    private final class Watcher: NSResponder {
        var entered: () -> Void = {}
        var moved: () -> Void = {}
        var left: () -> Void = {}
        override func mouseEntered(with event: NSEvent) { entered() }
        override func mouseMoved(with event: NSEvent) { moved() }
        override func mouseExited(with event: NSEvent) { left() }
    }

    private let watcher = Watcher()

    func watch(entered: @escaping () -> Void, moved: @escaping () -> Void, left: @escaping () -> Void) {
        watcher.entered = entered
        watcher.moved = moved
        watcher.left = left
        addTrackingArea(NSTrackingArea(
            rect: .zero, options: [.mouseEnteredAndExited, .mouseMoved, .activeAlways, .inVisibleRect], owner: watcher, userInfo: nil
        ))
    }
}

/// One preview card.
@MainActor
final class PreviewCard: ObservableObject, Identifiable {
    let capture: CapturedScreenshot
    let panel: PreviewThumbnailPanel
    let imageSize: CGSize

    /// A copy or save is in flight, including while the save panel is open.
    @Published fileprivate(set) var isBusy = false {
        didSet { if isBusy != oldValue { PreviewThumbnailController.shared.updateKeys() } }
    }
    /// The keyboard is on the cards and its keys act on this one.
    @Published fileprivate(set) var isMarked = false
    /// Only news that someone couldn't guess, such as a copy that failed. Usually empty.
    @Published fileprivate(set) var status = ""
    /// How often it has come back after being hidden, to forget what was pointed at before.
    @Published fileprivate(set) var showings = 0
    /// The picture with its marks, small enough to show.
    @Published fileprivate(set) var preview: CGImage

    /// Copied, saved, floating or in Captures: the card may go by itself.
    fileprivate var isSafe = false
    fileprivate var isHovered = false
    fileprivate var timer: Task<Void, Never>?

    fileprivate var panelSize: CGSize {
        PreviewThumbnailLayout.panelSize(imageSize: imageSize, showsStatus: !status.isEmpty)
    }
    fileprivate var hasKeyboard: Bool { panel.isKeyWindow }

    init(_ capture: CapturedScreenshot) {
        let imageSize = PreviewThumbnailLayout.imageSize(
            forPixelSize: CGSize(width: capture.image.width, height: capture.image.height),
            backingScale: capture.screen?.backingScaleFactor ?? 2
        )
        let panel = PreviewThumbnailPanel(
            contentRect: CGRect(origin: .zero, size: PreviewThumbnailLayout.panelSize(imageSize: imageSize)),
            styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false
        )
        self.capture = capture
        self.imageSize = imageSize
        self.panel = panel
        self.preview = capture.image
        panel.title = "DocShot Preview"
        panel.level = .floating
        panel.isFloatingPanel = true
        panel.hidesOnDeactivate = false
        // Tooltips are all that name the buttons, and DocShot is seldom the app in front.
        panel.allowsToolTipsWhenApplicationIsInactive = true
        panel.isReleasedWhenClosed = false
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
    }

    /// Back on screen after its capture was opened again and cancelled.
    func show() { PreviewThumbnailController.shared.show(self) }

    func close() { PreviewThumbnailController.shared.close(self) }
}

/// Shows a card for each screenshot (plan section 7, C0.6). A card never blocks anything: the
/// next capture can start while any number of them are up.
@MainActor
public final class PreviewThumbnailController: NSObject {
    public static let shared = PreviewThumbnailController()

    /// Every card still up, oldest first.
    private var cards: [PreviewCard] = []
    /// The card under the pointer, which the keys act on.
    private weak var hovered: PreviewCard?
    private var watch = CardKeyWatch()
    /// Ends the few seconds in which keys people type with work.
    private var typingKeysEnd: Task<Void, Never>?
    /// The keys taken from every other app now.
    private var heldKeys: [Int: KeyChord] = [:]
    /// Which kinds of key work for the card under the pointer.
    private var held = CardKeyWatch.Held.none
    /// Reads the keyboard while a card has it.
    private var keyMonitor: Any?
    private var mapChanges: AnyCancellable?

    /// A card has a copy or save in flight. A new capture must not start under the save panel.
    public var isBusy: Bool { cards.contains { $0.isBusy } }

    private override init() {
        super.init()
        mapChanges = KeySettings.shared.$map.dropFirst().sink { [weak self] _ in
            // Published just before it changes.
            Task { @MainActor in self?.updateKeys() }
        }
    }

    /// Shows a card for a picture that did not come from the capture screen (the debug hooks).
    func present(image: CGImage, on screen: NSScreen?, focusReturnApp: NSRunningApplication?) {
        let capture = CapturedScreenshot(
            image: image, history: MarkHistory(), source: nil, screen: screen, focusReturnApp: focusReturnApp, recording: nil
        )
        present(capture, how: .shortcut, copies: false)
    }

    /// Shows a finished capture and does what it was finished for.
    func present(_ capture: CapturedScreenshot, how: CaptureFinish, copies: Bool) {
        let card = PreviewCard(capture)
        if how == .edit, edit(card) { return }
        // Before it shows, so it opens at its full size.
        if !copies, how == .shortcut || how == .edit { card.status = PreviewCardResult.notCopied }

        let host = PreviewCardHost(rootView: AnyView(PreviewThumbnailView(card: card) { [weak self, weak card] action in
            guard let card else { return }
            self?.perform(action, on: card, fromCard: true)
        }))
        // The panel's size is worked out here, never by the view.
        host.sizingOptions = []
        host.watch(
            entered: { [weak self, weak card] in if let card { self?.pointerEntered(card) } },
            moved: { [weak self, weak card] in if let card { self?.pointerMoved(card) } },
            left: { [weak self, weak card] in if let card { self?.pointerLeft(card) } }
        )
        card.panel.contentView = host
        card.panel.keyboardChanged = { [weak self] in self?.keyboardMoved() }
        cards.append(card)
        rise(card)
        drawMarks(on: card)
        watchCaptures(for: card)

        // Unless the settings say otherwise, the keyboard stays with the user's app, so Cmd+V
        // pastes there at once. If the editor was kept as it was, the question about that brought
        // DocShot forward, and the app is on its way back.
        if how == .edit { takeKeyboardOnceAway(card) } else { takeKeyboard(card) }
        switch how {
        case .save: perform(.save, on: card, fromCard: false)
        case .float: perform(.float, on: card, fromCard: false)
        case .copy, .shortcut, .edit:
            if copies { perform(.copy, on: card, fromCard: false) }
        }
    }

    // MARK: - Cards coming and going

    /// Rises 8 points and fades in over dur-base by moving the window itself, so the system
    /// shadow follows (Reduce Motion: fade only).
    private func rise(_ card: PreviewCard) {
        arrange(except: card)
        let frame = frames(on: card.capture.screen)[ObjectIdentifier(card)] ?? card.panel.frame
        let reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        card.panel.alphaValue = 0
        card.panel.setFrame(reduceMotion ? frame : frame.offsetBy(dx: 0, dy: -Quiet.Space.s2), display: false)
        card.panel.orderFrontRegardless()
        NSAnimationContext.runAnimationGroup { context in
            context.duration = QuietTokens.durBase
            context.timingFunction = Quiet.Motion.easeOutCurve
            card.panel.animator().alphaValue = 1
            if !reduceMotion { card.panel.animator().setFrameOrigin(frame.origin) }
        }
    }

    /// Where each card on a display goes.
    private func frames(on screen: NSScreen?) -> [ObjectIdentifier: CGRect] {
        let here = cards.filter { $0.capture.screen == screen }
        let visible = (screen ?? NSScreen.main)?.visibleFrame ?? CGRect(x: 0, y: 0, width: 1200, height: 800)
        let frames = PreviewThumbnailLayout.stackedFrames(
            sizes: here.map { $0.panelSize }, visibleFrame: visible
        )
        return Dictionary(uniqueKeysWithValues: zip(here.map { ObjectIdentifier($0) }, frames))
    }

    /// Moves the cards up to make room, or down into a gap.
    private func arrange(except new: PreviewCard? = nil) {
        for screen in Set(cards.map { $0.capture.screen }) {
            let places = frames(on: screen)
            for card in cards where card !== new {
                if let frame = places[ObjectIdentifier(card)], card.panel.frame != frame {
                    card.panel.setFrame(frame, display: true, animate: false)
                }
            }
        }
        updateKeys()
    }

    /// Leaves at once (plan point 5): a fading panel would keep the keyboard and take clicks
    /// while it faded. If it had the keyboard, macOS gives it back to the app in front.
    func close(_ card: PreviewCard) {
        // Leaving starts the timer again, so it is stopped after.
        pointerLeft(card)
        card.timer?.cancel()
        card.panel.orderOut(nil)
        card.panel.close()
        // The view holds the card and the card holds the window, so this lets both go.
        card.panel.contentView = nil
        cards.removeAll { $0 === card }
        arrange()
    }

    private func hide(_ card: PreviewCard) {
        // A window that leaves the screen may not say that the pointer left it.
        pointerLeft(card)
        card.timer?.cancel()
        card.panel.orderOut(nil)
    }

    func show(_ card: PreviewCard) {
        guard cards.contains(where: { $0 === card }) else { return }
        card.showings += 1
        card.panel.orderFrontRegardless()
        restartTimer(card)
        takeKeyboard(card)
    }

    /// The time starts again whenever something about the card changes.
    private func restartTimer(_ card: PreviewCard) {
        card.timer?.cancel()
        let delay = PreviewCardTimer.delay(
            isSafe: card.isSafe, isInUse: card.isHovered || card.isBusy, settings: .current
        )
        guard let delay else { return }
        card.timer = Task { [weak self, weak card] in
            try? await Task.sleep(for: .seconds(delay))
            guard !Task.isCancelled, let self, let card else { return }
            // Time spent behind the capture screen doesn't count: nobody could see the card.
            // The settings may have changed meanwhile too.
            let state = CaptureCoordinator.shared.state
            if state == .selecting || state == .capturing || CaptureSettings.current.cardStays {
                self.restartTimer(card)
            } else {
                self.close(card)
            }
        }
    }

    /// Closes the card once a choice made on it has worked. Otherwise it stays, and says what went
    /// wrong if anything did.
    private func end(_ action: PreviewThumbnailAction, _ outcome: PreviewCardResult.Outcome, on card: PreviewCard, fromCard: Bool) {
        let result = PreviewCardResult(action, outcome, fromCard: fromCard)
        if result.isSafe { card.isSafe = true }
        // Saving has already given focus back to the app it was taken from.
        if result.closes { return action == .save ? close(card) : finish(card) }
        let size = card.panelSize
        card.status = result.status
        // The line of text changes its height, and the cards above it move.
        if card.panelSize != size { arrange() }
        restartTimer(card)
    }

    /// A screenshot kept in Captures is safe too.
    private func watchCaptures(for card: PreviewCard) {
        guard let recording = card.capture.recording else { return }
        Task { [weak self, weak card] in
            guard await recording.value != nil, let self, let card else { return }
            card.isSafe = true
            self.restartTimer(card)
        }
    }

    // MARK: - Actions

    /// - Parameter fromCard: chosen on the card, which then goes once it is copied or saved.
    private func perform(_ action: PreviewThumbnailAction, on card: PreviewCard, fromCard: Bool) {
        guard !card.isBusy else { return }

        switch action {
        case .discard:
            finish(card)
        case .edit:
            _ = edit(card)
        case .recapture:
            card.timer?.cancel()
            guard CaptureCoordinator.shared.recapture(card) else {
                NSSound.beep()
                // Also when the displays have changed since: the old picture no longer fits them.
                end(.recapture, .failed, on: card, fromCard: fromCard)
                return
            }
            hide(card)
        case .copy:
            copy(card, fromCard: fromCard)
        case .save:
            save(card, fromCard: fromCard)
        case .float:
            float(card, fromCard: fromCard)
        }
    }

    /// The editor takes the capture over, with its marks and their undo history. False when the
    /// editor is busy with another and the person kept that one.
    private func edit(_ card: PreviewCard) -> Bool {
        let state = CaptureCoordinator.shared.state
        guard state == .idle || state == .editing || state == .cancelled else { return false }
        let app = appInUse(card), hadKeyboard = card.hasKeyboard
        guard EditorWindowController.shared.mayOpenAnother() else {
            returnFocus(to: app, thenTo: hadKeyboard ? card : nil)
            return false
        }
        let capture = card.capture
        close(card)
        EditorWindowController.shared.presentEditor(
            with: capture.image, history: capture.history, recording: capture.recording, returningTo: app
        )
        return true
    }

    private func render(_ card: PreviewCard) async -> Data? {
        await ExportService.shared.exportPNG(
            baseImage: card.capture.image, annotations: card.capture.history.marks, cropRect: nil, exportSize: .native
        )
    }

    /// The card shows the marks as well as the picture.
    private func drawMarks(on card: PreviewCard) {
        guard !card.capture.history.marks.isEmpty else { return }
        Task {
            guard let png = await render(card), let image = FloatController.image(fromPNG: png) else { return }
            card.preview = image
        }
    }

    private func copy(_ card: PreviewCard, fromCard: Bool) {
        card.isBusy = true
        Task {
            let data = await render(card)
            card.isBusy = false
            if let data, OutputService.shared.copyToClipboard(pngData: data) {
                end(.copy, .done, on: card, fromCard: fromCard)
            } else {
                end(.copy, .failed, on: card, fromCard: fromCard)
                showError("Failed to copy screenshot to the clipboard.", for: card)
            }
        }
    }

    private func save(_ card: PreviewCard, fromCard: Bool) {
        card.isBusy = true
        Task {
            guard let data = await render(card) else {
                card.isBusy = false
                end(.save, .failed, on: card, fromCard: fromCard)
                showError("Failed to render the screenshot.", for: card)
                return
            }

            // The save panel needs DocShot in front; focus goes back once it is done.
            let app = appInUse(card), hadKeyboard = card.hasKeyboard
            NSApp.activate(ignoringOtherApps: true)
            let result = await OutputService.shared.saveWithPanel(pngData: data, parentWindow: nil)
            card.isBusy = false

            switch result {
            case .saved:
                returnFocus(to: app, thenTo: hadKeyboard && !fromCard ? card : nil)
                end(.save, .done, on: card, fromCard: fromCard)
            case .cancelled:
                returnFocus(to: app, thenTo: hadKeyboard ? card : nil)
                end(.save, .cancelled, on: card, fromCard: fromCard)
            case .failed(let message):
                end(.save, .failed, on: card, fromCard: fromCard)
                showError(message, for: card, returningTo: app, hadKeyboard: hadKeyboard)
            }
        }
    }

    private func float(_ card: PreviewCard, fromCard: Bool) {
        card.isBusy = true
        Task {
            let data = await render(card)
            card.isBusy = false
            guard let data, let image = FloatController.image(fromPNG: data) else {
                end(.float, .failed, on: card, fromCard: fromCard)
                showError("Failed to render the screenshot.", for: card)
                return
            }
            FloatController.shared.float(image)
            end(.float, .done, on: card, fromCard: fromCard)
        }
    }

    /// Closes the card. If anything brought DocShot forward on the way, focus goes back to the
    /// app the user was in; otherwise that app never lost it.
    private func finish(_ card: PreviewCard) {
        let docShotWasActive = NSApp.isActive
        close(card)
        if docShotWasActive { returnFocus(to: appInUse(card)) }
    }

    /// Reports a failure and leaves the card up, so the capture is not lost.
    /// - Parameters:
    ///   - app: where focus goes after, when DocShot is already in front. Nil asks which app is.
    ///   - hadKeyboard: whether the card gets the keyboard back. Nil asks the card.
    private func showError(
        _ message: String, for card: PreviewCard, returningTo app: NSRunningApplication? = nil, hadKeyboard: Bool? = nil
    ) {
        let app = app ?? appInUse(card), hadKeyboard = hadKeyboard ?? card.hasKeyboard
        // Busy while the alert is modal, so a capture request beeps instead of opening an
        // overlay underneath it.
        card.isBusy = true
        defer {
            card.isBusy = false
            restartTimer(card)
        }
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = "DocShot"
        alert.informativeText = message
        alert.addButton(withTitle: "OK")
        alert.runModal()
        returnFocus(to: app, thenTo: hadKeyboard ? card : nil)
    }

    // MARK: - Focus

    /// The app focus should go back to. When DocShot itself is in front, that is the one that was
    /// in front when the screenshot was taken, or none while someone may be working in DocShot.
    private func appInUse(_ card: PreviewCard) -> NSRunningApplication? {
        let front = NSWorkspace.shared.frontmostApplication
        guard front?.processIdentifier == ProcessInfo.processInfo.processIdentifier else { return front }
        return NSApp.hasWorkWindow ? nil : card.capture.focusReturnApp
    }

    /// Gives focus back after something brought DocShot forward.
    /// - Parameter card: a card that had the keyboard, and gets it again.
    private func returnFocus(to app: NSRunningApplication?, thenTo card: PreviewCard? = nil) {
        let returns = app.map { !$0.isTerminated } ?? false
        if returns { app?.activate() }
        guard let card else { return }
        if returns { takeKeyboardOnceAway(card) } else { takeKeyboard(card) }
    }

    /// Gives a card the keyboard once another app is in front, or after a second if none comes. Any
    /// sooner and that app would take the keyboard as it comes forward.
    private func takeKeyboardOnceAway(_ card: PreviewCard) {
        Task { [weak self, weak card] in
            var waits = 20
            while waits > 0, NSApp.isActive {
                waits -= 1
                try? await Task.sleep(for: .milliseconds(50))
            }
            guard let self, let card else { return }
            self.takeKeyboard(card)
        }
    }

    // MARK: - The keyboard

    /// Gives a card the keyboard, if the settings ask for that. The app in use stays in front, and
    /// has the keyboard again when the card goes or the person clicks elsewhere.
    private func takeKeyboard(_ card: PreviewCard) {
        guard CaptureSettings.current.cardTakesKeyboard, !isCovered, NSApp.modalWindow == nil,
              card.panel.isVisible, cards.contains(where: { $0 === card }) else { return }
        card.panel.mayTakeKeyboard = true
        card.panel.makeKey()
    }

    private var cardWithKeyboard: PreviewCard? { cards.first { $0.hasKeyboard } }

    private func keyboardMoved() {
        if cardWithKeyboard == nil {
            if let monitor = keyMonitor { NSEvent.removeMonitor(monitor) }
            keyMonitor = nil
        } else if keyMonitor == nil {
            keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
                guard let self else { return event }
                return self.keyPressed(event)
            }
        }
        updateKeys()
    }

    /// A key pressed while a card has the keyboard. It acts on the card under the pointer, if there
    /// is one, as the pointer is the later choice.
    private func keyPressed(_ event: NSEvent) -> NSEvent? {
        guard let card = cardWithKeyboard, event.window === card.panel else { return event }
        if isCovered { return nil }
        if let chord = KeyLayout.chord(of: event), let command = KeySettings.shared.map.find(chord, in: .card),
           let action = PreviewThumbnailAction(command) {
            if !event.isARepeat { perform(action, on: hovered ?? card, fromCard: true) }
            return nil
        }
        // DocShot's own menu would act on the rest, so Cmd+Q would quit DocShot and not the app
        // in front.
        guard event.modifierFlags.contains(.command) else { return event }
        NSSound.beep()
        return nil
    }

    // MARK: - Pointer and keys

    private func pointerEntered(_ card: PreviewCard) {
        // Coming from another card, this can arrive before that one hears that it was left.
        if let old = hovered, old !== card { pointerLeft(old) }
        hovered = card
        card.isHovered = true
        watch.entered(at: NSEvent.mouseLocation)
        restartTimer(card)
        updateKeys()
    }

    private func pointerMoved(_ card: PreviewCard) {
        // A card that was covered may not have heard the pointer arrive.
        guard hovered === card else { return pointerEntered(card) }
        watch.moved(to: NSEvent.mouseLocation, at: ProcessInfo.processInfo.systemUptime)
        updateKeys()
    }

    private func pointerLeft(_ card: PreviewCard) {
        card.isHovered = false
        if hovered === card {
            hovered = nil
            watch.left()
            updateKeys()
        }
        restartTimer(card)
    }

    /// The capture screen, or choosing what to record, is using keys that a card has too.
    private var isCovered: Bool {
        switch RecordingCoordinator.shared.state {
        // Choosing and starting a recording use Escape and Return.
        case .permissionRequired, .selecting, .awaitingConfirmation, .starting: return true
        default: break
        }
        let state = CaptureCoordinator.shared.state
        return state == .selecting || state == .capturing
    }

    /// Takes the keys that should work now and lets go of the rest. The app in use keeps the
    /// keyboard: only these keys are taken from it, and only while the pointer is on a card.
    func updateKeys() {
        // A card that was covered, or moved from under a still pointer, may not say it was left.
        if let card = hovered, !card.panel.frame.contains(NSEvent.mouseLocation) { return pointerLeft(card) }
        typingKeysEnd?.cancel()
        let withKeyboard = cardWithKeyboard
        held = .none
        // A card with the keyboard hears its keys itself.
        if withKeyboard == nil, let hovered, !hovered.isBusy, !isCovered {
            held = watch.held(at: ProcessInfo.processInfo.systemUptime)
        }
        let marked = withKeyboard == nil ? nil : hovered ?? withKeyboard
        for card in cards where card.isMarked != (card === marked) { card.isMarked = card === marked }

        let keys = KeySettings.shared.map.cardKeys
        let wanted = keys.enumerated().filter { held.includes($0.element.chord) }.map(\.offset)
        let chords = Dictionary(uniqueKeysWithValues: wanted.map { ($0, keys[$0].chord) })
        if chords != heldKeys {
            heldKeys = chords
            let bindings = wanted.compactMap { number in
                KeyLayout.keyCode(for: keys[number].chord).map {
                    (number: number, binding: ShortcutBinding(chord: keys[number].chord, keyCode: $0))
                }
            }
            HotkeyService.shared.holdCardKeys(bindings) { [weak self] number in self?.pressed(number) }
        }

        guard held == .all else { return }
        let left = watch.typingSecondsLeft(at: ProcessInfo.processInfo.systemUptime)
        typingKeysEnd = Task { [weak self] in
            try? await Task.sleep(for: .seconds(left + 0.02))
            guard !Task.isCancelled else { return }
            self?.updateKeys()
        }
    }

    private func pressed(_ number: Int) {
        let keys = KeySettings.shared.map.cardKeys
        guard let card = hovered, keys.indices.contains(number), held.includes(keys[number].chord),
              let action = PreviewThumbnailAction(keys[number].command) else { return }
        perform(action, on: card, fromCard: true)
    }
}

/// A preview card in Quiet (pilot step 3, 24 November 2026): a floating `surface` panel with
/// `radius-lg` corners and the system shadow; the capture itself, which opens in the editor; a
/// line of text only when something went wrong; and the actions as icons. What each does, with its
/// shortcut, is in its tooltip and its spoken name. The accent marks what is pointed at.
struct PreviewThumbnailView: View {
    /// Redraws this view when the colour theme changes (C0.7).
    @ObservedObject var themeController = ThemeController.shared
    @ObservedObject var card: PreviewCard
    @ObservedObject var keySettings = KeySettings.shared
    let onAction: (PreviewThumbnailAction) -> Void

    init(card: PreviewCard, onAction: @escaping (PreviewThumbnailAction) -> Void) {
        self.card = card
        self.onAction = onAction
    }

    @State private var hoveringImage = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private typealias Layout = PreviewThumbnailLayout
    /// Concentric with the panel: its radius minus the padding between them.
    private static let imageRadius = Quiet.Radius.lg - PreviewThumbnailLayout.padding

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Quiet.Radius.lg, style: .continuous)
        VStack(spacing: Layout.padding) {
            capture
            if !card.status.isEmpty {
                Text(card.status)
                    .font(Quiet.Font.caption)
                    .foregroundStyle(Quiet.inkMuted)
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .frame(height: Layout.statusHeight)
            }
            buttons
                .disabled(card.isBusy)
                // A card hidden under the pointer never hears that it left.
                .id(card.showings)
        }
        .onChange(of: card.showings) { hoveringImage = false }
        .padding(Layout.padding)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(shape.fill(Quiet.surface))
        .overlay(shape.strokeBorder(card.isMarked ? Quiet.accentEdge : Quiet.line, lineWidth: card.isMarked ? 2 : 1))
        .clipShape(shape)
        // Its window is seldom key, but its buttons always work, so they never look switched off.
        .environment(\.controlActiveState, .key)
    }

    private var keys: Keymap { keySettings.map }

    private var capture: some View {
        Image(decorative: card.preview, scale: 1)
            .resizable()
            .interpolation(.high)
            .aspectRatio(contentMode: .fit)
            .frame(width: card.imageSize.width, height: card.imageSize.height)
            .clipShape(RoundedRectangle(cornerRadius: Self.imageRadius, style: .continuous))
            .overlay {
                if hoveringImage {
                    Image(systemName: PreviewThumbnailAction.edit.symbolName)
                        .font(.system(size: 15, weight: .medium))
                        .foregroundStyle(Quiet.onAccent)
                        .frame(width: Layout.buttonSize, height: Layout.buttonSize)
                        .background(Circle().fill(Quiet.accent))
                        .overlay(Circle().strokeBorder(Quiet.accentEdge, lineWidth: 1))
                        .shadow(color: Quiet.controlDrop, radius: 1, y: 1) // shadow-control
                        .transition(.opacity)
                        .accessibilityHidden(true)
                }
            }
            .contentShape(Rectangle())
            .onHover { inside in
                withAnimation(reduceMotion ? nil : Quiet.Motion.instant) { hoveringImage = inside }
            }
            .onTapGesture { onAction(.edit) }
            .help(keys.titled("Open in the editor", .cardEdit))
            .accessibilityLabel("Screenshot preview")
            .accessibilityHint("Opens the screenshot in the editor")
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { onAction(.edit) }
    }

    private var buttons: some View {
        HStack(spacing: Layout.buttonSpacing) {
            ForEach(PreviewThumbnailAction.displayOrder.filter { $0 != .discard }, id: \.self) { action in
                ThumbnailIconButton(action: action, keys: keys, size: Layout.buttonSize) { onAction(action) }
            }
            // Not a Spacer, which would add a gap of its own.
            ThumbnailIconButton(action: .discard, keys: keys, size: Layout.closeButtonSize) { onAction(.discard) }
                .frame(maxWidth: .infinity, alignment: .trailing)
        }
        .frame(height: Layout.buttonSize)
    }
}

/// An action as an icon in a box that fills with the accent when it is pointed at.
private struct ThumbnailIconButton: View {
    @ObservedObject var themeController = ThemeController.shared
    let action: PreviewThumbnailAction
    let keys: Keymap
    let size: CGFloat
    let perform: () -> Void

    @State private var hovering = false
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// Close is smaller and has no outline, so it does not compete with the rest.
    private var isOutlined: Bool { action != .discard }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Quiet.Radius.sm, style: .continuous)
        let isLit = hovering && isEnabled
        Button(action: perform) {
            Image(systemName: action.symbolName)
                .font(.system(size: isOutlined ? 15 : 12, weight: .medium))
                .foregroundStyle(isLit ? Quiet.onAccent : Quiet.ink)
                .frame(width: size, height: size)
                .background(shape.fill(isLit ? Quiet.accent : Color.clear))
                .overlay(shape.strokeBorder(isLit ? Quiet.accentEdge : isOutlined ? Quiet.line : Color.clear, lineWidth: 1))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { inside in
            withAnimation(reduceMotion ? nil : Quiet.Motion.instant) { hovering = inside }
        }
        .help(action.help(keys))
        .accessibilityLabel(action.help(keys))
    }
}
