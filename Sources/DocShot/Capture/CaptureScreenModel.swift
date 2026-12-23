import AppKit
import SwiftUI

/// Joins one capture session to the overlays that show it, one for each display. It owns no
/// rules: every press and key goes to `CaptureSession`.
@MainActor
final class CaptureScreenModel: ObservableObject {
    /// What the toolbar shows. Published only when it changes, so moving the pointer doesn't
    /// rebuild it.
    struct Bar: Equatable {
        var tool = AnnotationTool.region
        var styledTool: AnnotationTool?
        var style = MarkStyle()
        var canUndo = false
        var canRedo = false
        var canBringBack = false
        /// The open region, in desktop pixels.
        var region: CGRect?
        /// The display the toolbar is on, in desktop pixels.
        var display = CGRect.zero
        /// A drag is under way: the toolbar gets out of its way.
        var isAway = false
    }

    /// What follows the pointer.
    struct Hints: Equatable {
        var pointer = CGPoint.zero
        var label: String?
        /// The region or window the label belongs to; nil puts it beside the pointer.
        var labelled: CGRect?
        var showsLens = false
        var showsHelp = false
    }

    private(set) var session: CaptureSession
    private(set) var frozen: FrozenDesktop
    /// The frozen displays as the marks' drawing needs them.
    private(set) var picture: MarkPicture
    private var windows: [WindowInfo]

    @Published private(set) var bar = Bar()
    @Published private(set) var hints = Hints()
    @Published var openPicker: MarkColour?
    let readout = ColorReadoutModel()

    /// Space is held during a drag: the region is carried along.
    private var isSpaceHeld = false
    /// The pointer is on the toolbar, where the magnifier would be in the way.
    var isOverToolbar = false { didSet { if isOverToolbar != oldValue { refresh() } } }
    private var hasEnded = false

    /// Redraws the overlays.
    var redraw: () -> Void = {}
    var ended: (CaptureSession.Outcome) -> Void = { _ in }
    /// Takes the picture again.
    var retake: () -> Void = {}
    /// What has been typed so far, from whichever display has the text field.
    var typedText: () -> String? = { nil }

    init(session: CaptureSession, frozen: FrozenDesktop, windows: [WindowInfo]) {
        self.session = session
        self.frozen = frozen
        self.picture = frozen.picture
        self.windows = windows
        refresh()
    }

    /// The setup a session needs for this desktop and these windows.
    static func setup(_ frozen: FrozenDesktop, windows: [WindowInfo]) -> CaptureSession.Setup {
        CaptureSession.Setup(
            desktop: frozen.bounds,
            displays: frozen.displays.map { frozen.rect(fromGlobal: $0.frameInCG) },
            windows: windows.map { frozen.rect(fromGlobal: $0.boundsInCG) },
            unit: frozen.scale
        )
    }

    /// The clicked window, for a capture of that window alone.
    func window(at index: Int) -> WindowInfo? { windows.indices.contains(index) ? windows[index] : nil }

    func refreeze(_ frozen: FrozenDesktop, windows: [WindowInfo]) {
        self.frozen = frozen
        self.picture = frozen.picture
        self.windows = windows
        readout.clear()
        perform { $0.refreeze(Self.setup(frozen, windows: windows)) }
    }

    func perform(_ change: (inout CaptureSession) -> Void) {
        guard !hasEnded else { return }
        change(&session)
        refresh()
    }

    /// Ends typing and keeps the text. Everything but the text's own options does this first,
    /// so words still being typed are never missing from the screenshot.
    func endTyping() {
        guard session.typingAt != nil else { return }
        let text = typedText()
        perform { session in
            if let text { session.finishText(text) } else { session.abandonTyping() }
        }
    }

    /// For buttons that move on from the text being typed.
    func act(_ change: (inout CaptureSession) -> Void) {
        endTyping()
        perform(change)
    }

    // MARK: Pointer and keys

    func modifiers(_ flags: NSEvent.ModifierFlags) -> CaptureModifiers {
        var held: CaptureModifiers = []
        if flags.contains(.shift) { held.insert(.shift) }
        if flags.contains(.command) { held.insert(.command) }
        if flags.contains(.option) { held.insert(.option) }
        if flags.contains(.control) || isSpaceHeld { held.insert(.carry) }
        return held
    }

    func pointerMoved(toGlobal point: CGPoint, flags: NSEvent.ModifierFlags) {
        let held = modifiers(flags)
        perform { $0.move(to: frozen.point(fromGlobal: point), modifiers: held) }
    }

    func pointerPressed(atGlobal point: CGPoint, flags: NSEvent.ModifierFlags, clicks: Int) {
        let place = frozen.point(fromGlobal: point), held = modifiers(flags)
        openPicker = nil
        if session.tool == .eyedropper {
            guard let colour = frozen.colour(at: place) else { return NSSound.beep() }
            perform { $0.picked(colour) }
            return
        }
        perform { session in
            if clicks == 2, session.editText(at: place) { return }
            session.press(at: place, modifiers: held)
        }
    }

    func pointerReleased(atGlobal point: CGPoint, flags: NSEvent.ModifierFlags) {
        let held = modifiers(flags)
        perform { $0.release(at: frozen.point(fromGlobal: point), modifiers: held) }
    }

    func secondaryPressed(atGlobal point: CGPoint) {
        perform { $0.pressSecondary(at: frozen.point(fromGlobal: point)) }
    }

    /// A key while no text field has the keyboard. False leaves it to anyone else.
    func keyDown(_ event: NSEvent) -> Bool {
        let flags = event.modifierFlags
        if event.keyCode == 53, openPicker != nil {
            openPicker = nil
            return true
        }
        if event.keyCode == 53, session.typingAt != nil {
            endTyping()
            return true
        }
        if event.keyCode == 49, session.isDragging {
            isSpaceHeld = true
            return true
        }
        guard let key = CaptureKey(keyCode: event.keyCode, characters: event.charactersIgnoringModifiers) else { return false }
        if key == .character("r"), flags.contains(.command) {
            retake()
            return true
        }
        let held = modifiers(flags)
        var isKnown = false
        perform { isKnown = $0.key(key, modifiers: held) }
        return isKnown
    }

    func keyUp(_ event: NSEvent) {
        if event.keyCode == 49 { isSpaceHeld = false }
    }

    // MARK: What the views show

    private func refresh() {
        if let outcome = session.outcome {
            guard !hasEnded else { return }
            hasEnded = true
            ended(outcome)
            return
        }
        let newBar = currentBar()
        if bar != newBar {
            // A picker for a tool that has changed would set the wrong mark's colour.
            if bar.styledTool != newBar.styledTool { openPicker = nil }
            bar = newBar
        }
        let newHints = currentHints()
        if hints != newHints { hints = newHints }
        if hints.showsLens {
            let missing = frozen.displays.filter { display in
                !frozen.snapshots.contains { $0.descriptor.displayID == display.displayID }
            }
            readout.update(
                globalPoint: frozen.globalPoint(from: session.pointer), snapshots: frozen.snapshots, unavailableDescriptors: missing
            )
        } else {
            readout.clear()
        }
        redraw()
    }

    private func currentBar() -> Bar {
        var new = Bar()
        new.tool = session.tool
        new.styledTool = session.styledTool
        new.style = session.shownStyle
        new.canUndo = session.canUndo
        new.canRedo = session.canRedo
        new.canBringBack = session.canBringBack
        new.region = session.hasOpenRegion ? session.region : nil
        new.isAway = session.isDragging
        if openPicker != nil, bar.display != .zero {
            // An open picker stays put when the pointer wanders onto another display.
            new.display = bar.display
        } else if let region = new.region {
            let middle = CGPoint(x: region.midX, y: region.midY)
            new.display = session.setup.displays.first { $0.contains(middle) } ?? session.activeDisplay
        } else {
            new.display = session.activeDisplay
        }
        return new
    }

    private func currentHints() -> Hints {
        var new = Hints()
        new.pointer = session.pointer
        if session.isTurning, let mark = session.selected {
            new.label = "\(Int((mark.rotation * 180 / .pi).rounded()) % 360)°"
        } else if let shown = session.region ?? session.hover {
            new.label = "\(Int(shown.width)) × \(Int(shown.height))"
            new.labelled = shown
            if session.region == nil,
               let window = windows.first(where: { $0.boundsInCG.contains(frozen.globalPoint(from: session.pointer)) }) {
                let name = window.ownerName + (window.title.isEmpty ? "" : ": \(window.title)")
                new.label = "\(name)  \(Int(shown.width)) × \(Int(shown.height))"
            }
        }
        let picksRegion = session.tool == .region && !session.hasOpenRegion
        new.showsLens = !isOverToolbar && (picksRegion || session.tool == .eyedropper)
        new.showsHelp = picksRegion && !session.isDragging
        return new
    }
}
