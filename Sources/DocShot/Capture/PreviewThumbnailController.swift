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

/// A borderless panel that never takes the keyboard: the app the user was in keeps it, and a
/// card's own keys are taken one by one (see `PreviewThumbnailController.updateKeys`).
final class PreviewThumbnailPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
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
    /// Which of its keys work now; they are lit.
    @Published fileprivate(set) var heldKeys = CardKeyWatch.Held.none
    /// Where the screenshot has gone so far.
    @Published fileprivate(set) var status = "Not copied"
    /// The picture with its marks, small enough to show.
    @Published fileprivate(set) var preview: CGImage

    /// Copied, saved, floating or in Captures: the card may go by itself.
    fileprivate var isSafe = false
    fileprivate var isHovered = false
    fileprivate var timer: Task<Void, Never>?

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

        let host = PreviewCardHost(rootView: AnyView(PreviewThumbnailView(card: card) { [weak self, weak card] action in
            guard let card else { return }
            self?.perform(action, on: card)
        }))
        host.watch(
            entered: { [weak self, weak card] in if let card { self?.pointerEntered(card) } },
            moved: { [weak self, weak card] in if let card { self?.pointerMoved(card) } },
            left: { [weak self, weak card] in if let card { self?.pointerLeft(card) } }
        )
        card.panel.contentView = host
        cards.append(card)
        rise(card)
        drawMarks(on: card)
        watchCaptures(for: card)

        // The keyboard stays with the user's app, so Cmd+V pastes there at once.
        switch how {
        case .save: perform(.save, on: card)
        case .float: perform(.float, on: card)
        case .copy, .shortcut, .edit:
            if copies { perform(.copy, on: card) }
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
            sizes: here.map { PreviewThumbnailLayout.panelSize(imageSize: $0.imageSize) }, visibleFrame: visible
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
    /// while it faded.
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
        card.panel.orderFrontRegardless()
        restartTimer(card)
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

    /// `isSafe` says the screenshot has been copied, saved or floated, so the card may go.
    private func say(_ status: String, on card: PreviewCard, isSafe: Bool) {
        card.status = status
        if isSafe { card.isSafe = true }
        restartTimer(card)
    }

    /// A screenshot kept in Captures is safe too.
    private func watchCaptures(for card: PreviewCard) {
        guard let recording = card.capture.recording else { return }
        Task { [weak self, weak card] in
            guard await recording.value != nil, let self, let card else { return }
            self.say(card.isSafe || card.isBusy ? card.status : "In Captures, not copied", on: card, isSafe: true)
        }
    }

    // MARK: - Actions

    private func perform(_ action: PreviewThumbnailAction, on card: PreviewCard) {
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
                say(card.capture.source == nil ? card.status : "Can’t recapture now", on: card, isSafe: false)
                return
            }
            hide(card)
        case .copy:
            copy(card)
        case .save:
            save(card)
        case .float:
            float(card)
        }
    }

    /// The editor takes the capture over, with its marks and their undo history. False when the
    /// editor is busy with another and the person kept that one.
    private func edit(_ card: PreviewCard) -> Bool {
        let state = CaptureCoordinator.shared.state
        guard state == .idle || state == .editing || state == .cancelled else { return false }
        guard EditorWindowController.shared.mayOpenAnother() else {
            returnFocus(card)
            return false
        }
        let capture = card.capture
        close(card)
        EditorWindowController.shared.presentEditor(with: capture.image, history: capture.history, recording: capture.recording)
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

    private func copy(_ card: PreviewCard) {
        card.isBusy = true
        card.status = "Copying…"
        Task {
            let data = await render(card)
            card.isBusy = false
            if let data, OutputService.shared.copyToClipboard(pngData: data) {
                say("Copied to the clipboard", on: card, isSafe: true)
            } else {
                say("Couldn’t copy", on: card, isSafe: false)
                showError("Failed to copy screenshot to the clipboard.", for: card)
            }
        }
    }

    private func save(_ card: PreviewCard) {
        card.isBusy = true
        Task {
            guard let data = await render(card) else {
                card.isBusy = false
                showError("Failed to render the screenshot.", for: card)
                return
            }

            // The save panel needs DocShot in front; focus goes back once it is done.
            NSApp.activate(ignoringOtherApps: true)
            let result = await OutputService.shared.saveWithPanel(pngData: data, parentWindow: nil)
            card.isBusy = false
            returnFocus(card)

            switch result {
            case .saved: say("Saved", on: card, isSafe: true)
            case .cancelled: say(card.isSafe ? card.status : "Not saved", on: card, isSafe: false)
            case .failed(let message): showError(message, for: card)
            }
        }
    }

    private func float(_ card: PreviewCard) {
        card.isBusy = true
        Task {
            let data = await render(card)
            card.isBusy = false
            guard let data, let image = FloatController.image(fromPNG: data) else {
                showError("Failed to render the screenshot.", for: card)
                return
            }
            FloatController.shared.float(image)
            say("Floating", on: card, isSafe: true)
        }
    }

    /// Closes the card. If anything brought DocShot forward on the way, focus goes back to the
    /// app the user was in; otherwise that app never lost it.
    private func finish(_ card: PreviewCard) {
        let docShotWasActive = NSApp.isActive
        close(card)
        if docShotWasActive, EditorWindowController.shared.currentWindow == nil { returnFocus(card) }
    }

    /// Reports a failure and leaves the card up, so the capture is not lost.
    private func showError(_ message: String, for card: PreviewCard) {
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
        returnFocus(card)
    }

    private func returnFocus(_ card: PreviewCard) {
        guard let app = card.capture.focusReturnApp, !app.isTerminated else { return }
        app.activate()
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

    /// Takes the keys that should work now and lets go of the rest. The app in use keeps the
    /// keyboard: only these keys are taken from it, and only while the pointer is on a card.
    func updateKeys() {
        // A card that was covered, or moved from under a still pointer, may not say it was left.
        if let card = hovered, !card.panel.frame.contains(NSEvent.mouseLocation) { return pointerLeft(card) }
        typingKeysEnd?.cancel()
        let state = CaptureCoordinator.shared.state
        let isCovered: Bool
        switch RecordingCoordinator.shared.state {
        // Choosing and starting a recording use Escape and Return.
        case .permissionRequired, .selecting, .awaitingConfirmation, .starting: isCovered = true
        default: isCovered = state == .selecting || state == .capturing
        }
        var held = CardKeyWatch.Held.none
        if let hovered, !hovered.isBusy, !isCovered {
            held = watch.held(at: ProcessInfo.processInfo.systemUptime)
        }
        for card in cards {
            let now = card === hovered ? held : .none
            if card.heldKeys != now { card.heldKeys = now }
        }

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
        guard let card = hovered, keys.indices.contains(number), card.heldKeys.includes(keys[number].chord),
              let action = PreviewThumbnailAction.allCases.first(where: { $0.command == keys[number].command }) else { return }
        perform(action, on: card)
    }
}

/// A preview card in Quiet (pilot step 3, 24 November 2026): a floating `surface` panel with
/// `radius-lg` corners and the system shadow; the capture itself, which shows an Edit pill under
/// the pointer; a line that says where it has gone; one accent button, Copy, labelled with its
/// key; and the rest as icons with their keys under them, lit while pressing them would work.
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
        VStack(spacing: Layout.padding) {
            capture
            Text(card.status)
                .font(Quiet.Font.caption)
                .foregroundStyle(Quiet.inkMuted)
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)
                .frame(height: Layout.statusHeight)
            buttons
                .disabled(card.isBusy)
        }
        .padding(Layout.padding)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(RoundedRectangle(cornerRadius: Quiet.Radius.lg, style: .continuous).fill(Quiet.surface))
        .overlay(RoundedRectangle(cornerRadius: Quiet.Radius.lg, style: .continuous).strokeBorder(Quiet.line, lineWidth: 1))
        .clipShape(RoundedRectangle(cornerRadius: Quiet.Radius.lg, style: .continuous))
        // Its window is never key, but its buttons always work, so they never look switched off.
        .environment(\.controlActiveState, .key)
    }

    private var keys: Keymap { keySettings.map }

    /// Whether pressing the action's shortcut would work now.
    private func isLit(_ action: PreviewThumbnailAction) -> Bool {
        keys[action.command].map { card.heldKeys.includes($0) } ?? false
    }

    private var capture: some View {
        Image(decorative: card.preview, scale: 1)
            .resizable()
            .interpolation(.high)
            .aspectRatio(contentMode: .fit)
            .frame(width: card.imageSize.width, height: card.imageSize.height)
            .clipShape(RoundedRectangle(cornerRadius: Self.imageRadius, style: .continuous))
            .overlay {
                if hoveringImage {
                    Label("Edit", systemImage: "pencil")
                        .font(Quiet.Font.ui)
                        .foregroundStyle(Quiet.ink)
                        .padding(.horizontal, Quiet.Space.s3)
                        .padding(.vertical, Quiet.Space.s1)
                        .background(Capsule().fill(Quiet.surface))
                        .overlay(Capsule().strokeBorder(Quiet.line, lineWidth: 1))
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
            Button {
                onAction(.copy)
            } label: {
                HStack(spacing: Quiet.Space.s2) {
                    AccentButtonLabel("Copy")
                    if keys[.cardCopy] != nil {
                        AccentButtonLabel(keys.label(.cardCopy)).opacity(isLit(.copy) ? 1 : 0.6)
                    }
                }
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .tint(Quiet.accent)
            .frame(width: Layout.copyButtonWidth)
            .help(PreviewThumbnailAction.copy.help(keys))
            .accessibilityLabel("Copy")

            Spacer(minLength: 0)

            ForEach(PreviewThumbnailAction.displayOrder.filter { $0 != .copy }, id: \.self) { action in
                ThumbnailIconButton(action: action, keys: keys, isLit: isLit(action)) { onAction(action) }
            }
        }
        .frame(height: Layout.buttonRowHeight)
    }
}

/// Every action but Copy: the icon with its key under it, a neutral hover fill.
private struct ThumbnailIconButton: View {
    let action: PreviewThumbnailAction
    let keys: Keymap
    let isLit: Bool
    let perform: () -> Void

    @State private var hovering = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Button(action: perform) {
            VStack(spacing: Quiet.Space.s1) {
                Image(systemName: action.symbolName)
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(Quiet.ink)
                Text(keys.label(action.command))
                    .font(Quiet.Font.caption)
                    .foregroundStyle(isLit ? Quiet.ink : Quiet.inkFaint)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
            }
            .frame(width: PreviewThumbnailLayout.buttonWidth, height: PreviewThumbnailLayout.buttonRowHeight)
            .background(
                RoundedRectangle(cornerRadius: Quiet.Radius.sm, style: .continuous)
                    .fill(hovering ? Quiet.hover : Color.clear)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { inside in
            withAnimation(reduceMotion ? nil : Quiet.Motion.instant) { hovering = inside }
        }
        .help(action.help(keys))
        .accessibilityLabel(action.title)
    }
}
