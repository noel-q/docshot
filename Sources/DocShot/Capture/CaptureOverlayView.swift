import AppKit
import SwiftUI

/// One display's capture screen: the frozen picture, the marks, what is being drawn, and the
/// toolbar, each on its own layer so a drag redraws only what it changes. All of them run down
/// from the top left, like the marks' coordinates.
@MainActor
final class CaptureOverlayView: NSView, NSTextViewDelegate {
    private let model: CaptureScreenModel
    /// This display in global Core Graphics points.
    private let displayFrame: CGRect
    private let primaryHeight: CGFloat
    private let pictureView = NSView()
    private let marksView: CaptureMarksView
    private let canvasView: CaptureCanvasView
    private var toolbarHost: CaptureToolbarHost?
    private var typingField: NSTextView?

    override var isFlipped: Bool { true }

    init(model: CaptureScreenModel, displayFrame: CGRect, primaryHeight: CGFloat) {
        self.model = model
        self.displayFrame = displayFrame
        self.primaryHeight = primaryHeight
        marksView = CaptureMarksView(model: model, displayFrame: displayFrame)
        canvasView = CaptureCanvasView(model: model, displayFrame: displayFrame)
        super.init(frame: CGRect(origin: .zero, size: displayFrame.size))

        // A layer of our own, set before wantsLayer, so AppKit never draws over its picture.
        let layer = CALayer()
        layer.contentsGravity = .resize
        layer.magnificationFilter = .nearest
        pictureView.layer = layer
        pictureView.wantsLayer = true
        for view in [pictureView, marksView, canvasView] {
            view.frame = bounds
            view.autoresizingMask = [.width, .height]
            addSubview(view)
        }
        canvasView.owner = self

        let host = CaptureToolbarHost(rootView: AnyView(EmptyView()))
        host.sizingOptions = []
        host.frame = bounds
        host.autoresizingMask = [.width, .height]
        host.rootView = AnyView(CaptureToolbarOverlay(
            model: model, readout: model.readout,
            area: model.frozen.rect(fromGlobal: displayFrame), scale: model.frozen.scale,
            toolbarMoved: { [weak host] in host?.toolbarFrame = $0 }
        ))
        addSubview(host)
        toolbarHost = host
        showPicture()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    /// The frozen picture of this display. With none, the window stays clear and the live
    /// screen shows through; that display is then captured live.
    func showPicture() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        pictureView.layer?.contents = model.frozen.snapshots.first { $0.descriptor.frameInCG == displayFrame }?.image
        CATransaction.commit()
        marksView.needsDisplay = true
        refresh()
    }

    /// Something in the session changed.
    func refresh() {
        marksView.update()
        canvasView.update(isOverToolbar: isOverToolbar)
        updateTyping()
    }

    /// The pointer moved, on any display. Global Core Graphics points.
    func pointerMoved(to point: CGPoint) {
        guard displayFrame.contains(point) else { return }
        model.isOverToolbar = isOverToolbar
    }

    private var isOverToolbar: Bool {
        guard let frame = toolbarHost?.toolbarFrame, let window else { return false }
        return frame.contains(convert(window.mouseLocationOutsideOfEventStream, from: nil))
    }

    /// Where an event happened, in global Core Graphics points. A drag that began here goes on
    /// reporting here after it crosses onto another display.
    func globalPoint(of event: NSEvent) -> CGPoint {
        guard let window = event.window else { return .zero }
        return DisplayGeometry.cocoaToCGPoint(window.convertPoint(toScreen: event.locationInWindow), mainScreenHeight: primaryHeight)
    }

    // MARK: Typing

    var typedText: String? { typingField?.string }

    /// Shows a text field where the session is typing, looking like the mark it will become. It
    /// stays level even over text that is turned.
    private func updateTyping() {
        let session = model.session
        let area = model.frozen.rect(fromGlobal: displayFrame), scale = model.frozen.scale
        // Text dragged partly off the desktop is typed over at its edge.
        let desktop = session.setup.desktop
        let typingAt = session.typingAt.map {
            CGPoint(x: min(max($0.x, desktop.minX), desktop.maxX - 1), y: min(max($0.y, desktop.minY), desktop.maxY - 1))
        }
        guard let place = typingAt, area.contains(place) else {
            if typingField != nil { removeTypingField() }
            return
        }
        let field = typingField ?? addTypingField(text: typedOverText)
        let style = session.shownStyle
        let face = TextFace(bold: style.extras.bold, italic: style.extras.italic)
        let isBoxed = style.textFill != nil || style.textBorder
        let font = TextBoxLayout.font(size: style.fontSize / scale, face: face)
        let padding = TextBoxLayout.padding(fontSize: style.fontSize, boxed: isBoxed) / scale
        field.font = font
        field.textColor = style.colour.nsColor
        field.insertionPointColor = style.colour.nsColor
        field.drawsBackground = style.textFill != nil
        field.backgroundColor = style.textFill?.nsColor ?? .clear
        field.textContainerInset = NSSize(width: padding, height: padding)
        field.layer?.borderColor = style.textBorderColour?.nsColor.cgColor
        field.layer?.borderWidth = style.textBorder ? TextBoxLayout.borderWidth(fontSize: style.fontSize) / scale : 0
        field.setFrameOrigin(CGPoint(x: (place.x - area.minX) / scale, y: (place.y - area.minY) / scale))
        fitTypingField()
    }

    private var typedOverText: String {
        let session = model.session
        guard case .text(_, let text, _)? = session.marks.first(where: { $0.id == session.typingOver })?.type else { return "" }
        return text
    }

    private func addTypingField(text: String) -> NSTextView {
        let field = NSTextView(frame: CGRect(x: 0, y: 0, width: 40, height: 20))
        field.isRichText = false
        field.allowsUndo = true
        field.isContinuousSpellCheckingEnabled = false
        field.wantsLayer = true
        // Text runs on until Shift+Return; the mark is never wrapped either.
        field.textContainer?.lineFragmentPadding = 0
        field.textContainer?.widthTracksTextView = false
        field.textContainer?.size = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        field.isHorizontallyResizable = false
        field.isVerticallyResizable = false
        field.string = text
        field.delegate = self
        if let host = toolbarHost {
            addSubview(field, positioned: .below, relativeTo: host)
        } else {
            addSubview(field)
        }
        typingField = field
        window?.makeKey()
        window?.makeFirstResponder(field)
        field.selectAll(nil)
        return field
    }

    private func removeTypingField() {
        typingField?.delegate = nil
        typingField?.removeFromSuperview()
        typingField = nil
        window?.makeFirstResponder(canvasView)
    }

    private func fitTypingField() {
        guard let field = typingField, let container = field.textContainer, let layout = field.layoutManager else { return }
        layout.ensureLayout(for: container)
        let used = layout.usedRect(for: container).size
        let line = layout.defaultLineHeight(for: field.font ?? NSFont.systemFont(ofSize: 12))
        let inset = field.textContainerInset
        field.setFrameSize(NSSize(
            // Room for the caret after the last letter.
            width: ceil(max(used.width, line / 2)) + inset.width * 2 + 4, height: ceil(max(used.height, line)) + inset.height * 2
        ))
    }

    func textDidChange(_ notification: Notification) { fitTypingField() }

    /// Return ends the text and Shift+Return starts a line. Escape keeps what was typed too.
    func textView(_ textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
        switch commandSelector {
        case #selector(NSResponder.insertNewline(_:)):
            if NSApp.currentEvent?.modifierFlags.contains(.shift) == true {
                textView.insertNewlineIgnoringFieldEditor(nil)
            } else {
                model.endTyping()
            }
            return true
        case #selector(NSResponder.cancelOperation(_:)):
            model.endTyping()
            return true
        default:
            return false
        }
    }
}

/// Hosts the toolbar over the whole display, but takes only the presses that are on it.
private final class CaptureToolbarHost: FirstMouseHostingView<AnyView> {
    var toolbarFrame: CGRect?

    override func hitTest(_ point: NSPoint) -> NSView? {
        guard let toolbarFrame, toolbarFrame.contains(convert(point, from: superview)) else { return nil }
        return super.hitTest(point)
    }
}

/// The finished marks.
@MainActor
private final class CaptureMarksView: NSView {
    private let model: CaptureScreenModel
    private let displayFrame: CGRect
    private var drawn: [AnnotationItem] = []
    private var drawnTyping: UUID?

    override var isFlipped: Bool { true }

    init(model: CaptureScreenModel, displayFrame: CGRect) {
        self.model = model
        self.displayFrame = displayFrame
        super.init(frame: .zero)
        wantsLayer = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    func update() {
        let session = model.session
        guard session.marks != drawn || session.typingOver != drawnTyping else { return }
        drawn = session.marks
        drawnTyping = session.typingOver
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        guard !drawn.isEmpty, let context = NSGraphicsContext.current?.cgContext else { return }
        useDesktopPixels(context, model.frozen, displayFrame)
        // The text being changed is hidden while the text field stands in for it.
        MarkRenderer.draw(drawn, hiding: drawnTyping, in: context, picture: model.picture)
    }
}

/// Makes a display's context count in the frozen desktop's pixels.
private func useDesktopPixels(_ context: CGContext, _ frozen: FrozenDesktop, _ displayFrame: CGRect) {
    let area = frozen.rect(fromGlobal: displayFrame)
    context.scaleBy(x: 1 / frozen.scale, y: 1 / frozen.scale)
    context.translateBy(x: -area.minX, y: -area.minY)
}

/// What is being drawn or chosen now, and every press and drag.
@MainActor
private final class CaptureCanvasView: NSView {
    /// Everything this view draws, to tell a real change from the pointer moving.
    private struct Shown: Equatable {
        var isDimmed = false
        /// The part left bright: the region, or the window a click would take.
        var bright: CGRect?
        var hasRegionHandles = false
        var draft: AnnotationItem?
        var selected: AnnotationItem?
        var showsMarkHandles = false
    }

    weak var owner: CaptureOverlayView?
    private let model: CaptureScreenModel
    private let displayFrame: CGRect
    private var shown = Shown()
    private var cursor = NSCursor.crosshair

    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }

    init(model: CaptureScreenModel, displayFrame: CGRect) {
        self.model = model
        self.displayFrame = displayFrame
        super.init(frame: .zero)
        wantsLayer = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    // MARK: State

    func update(isOverToolbar: Bool) {
        let session = model.session
        var new = Shown()
        new.isDimmed = session.tool == .region || session.region != nil
        new.bright = session.region ?? session.hover
        new.hasRegionHandles = session.tool == .region && session.hasOpenRegion
        new.draft = session.draft
        if session.typingAt == nil, let selected = session.selected {
            new.selected = selected
            new.showsMarkHandles = session.tool == .select || !selected.isFreehand
        }
        if new != shown {
            shown = new
            needsDisplay = true
        }
        let wanted = isOverToolbar ? NSCursor.arrow : pointerCursor(session)
        if wanted !== cursor {
            cursor = wanted
            window?.invalidateCursorRects(for: self)
            cursor.set()
        }
    }

    private func pointerCursor(_ session: CaptureSession) -> NSCursor {
        switch session.pointerTarget {
        case .region:
            return session.isDragging ? .closedHand : .openHand
        case .regionHandle(let handle):
            return CanvasCursor.resize(direction: RegionHandle.allCases.firstIndex(of: handle) ?? 0)
        case .mark(let target):
            if session.isTurning { return .closedHand }
            return CanvasCursor.cursor(for: target, tool: session.tool, rotation: session.selected?.rotation ?? 0)
        }
    }

    override func resetCursorRects() { addCursorRect(bounds, cursor: cursor) }

    // MARK: Drawing

    override func draw(_ dirtyRect: NSRect) {
        guard let context = NSGraphicsContext.current?.cgContext else { return }
        useDesktopPixels(context, model.frozen, displayFrame)
        let scale = model.frozen.scale
        let area = model.frozen.rect(fromGlobal: displayFrame)
        let accent = NSColor(Quiet.accent).cgColor

        if shown.isDimmed {
            context.addRect(area)
            if let bright = shown.bright, bright.intersects(area) { context.addRect(bright.intersection(area)) }
            context.setFillColor(CGColor(gray: 0, alpha: 0.35))
            context.fillPath(using: .evenOdd)
            if let bright = shown.bright {
                context.setStrokeColor(accent)
                context.setLineWidth(2 * scale)
                context.stroke(bright.insetBy(dx: -scale, dy: -scale))
            }
        }
        if let draft = shown.draft {
            MarkRenderer.draw([draft], among: model.session.marks + [draft], in: context, picture: model.picture)
        }
        if shown.hasRegionHandles, let region = shown.bright {
            drawHandles(RegionHandle.allCases.map { $0.point(on: region) }, scale: scale, accent: accent, in: context)
        }
        if let selected = shown.selected { drawSelection(selected, scale: scale, accent: accent, in: context) }
    }

    private func drawSelection(_ mark: AnnotationItem, scale: CGFloat, accent: CGColor, in context: CGContext) {
        let handles = shown.showsMarkHandles ? mark.handlePositions(unit: scale) : []
        if mark.editFrame != nil {
            let corners = mark.corners
            context.saveGState()
            context.setStrokeColor(accent)
            context.setLineWidth(scale)
            context.setLineDash(phase: 0, lengths: [4 * scale, 3 * scale])
            context.addLines(between: corners)
            context.closePath()
            if let turn = handles.first(where: { $0.handle == .turn })?.point {
                context.move(to: CanvasView.nearerSide(of: corners, to: turn))
                context.addLine(to: turn)
            }
            context.strokePath()
            context.restoreGState()
        }
        drawHandles(handles.map(\.point), scale: scale, accent: accent, in: context)
    }

    private func drawHandles(_ points: [CGPoint], scale: CGFloat, accent: CGColor, in context: CGContext) {
        context.setFillColor(CGColor(gray: 1, alpha: 1))
        context.setStrokeColor(accent)
        context.setLineWidth(1.5 * scale)
        for point in points {
            let dot = CGRect(x: point.x - 5 * scale, y: point.y - 5 * scale, width: 10 * scale, height: 10 * scale)
            context.addEllipse(in: dot)
            context.drawPath(using: .fillStroke)
        }
    }

    // MARK: Pointer

    /// The capture screen opens over another app from a global shortcut, so DocShot is not
    /// active; taking the first press lets it start a drag instead of only waking the window.
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func mouseDown(with event: NSEvent) {
        guard let owner else { return }
        if model.session.typingAt != nil {
            // A press beside the text, on any display, ends the typing and keeps the text.
            model.endTyping()
            return
        }
        window?.makeKey()
        window?.makeFirstResponder(self)
        if event.modifierFlags.contains(.control) {
            model.secondaryPressed(atGlobal: owner.globalPoint(of: event))
            return
        }
        model.pointerPressed(atGlobal: owner.globalPoint(of: event), flags: event.modifierFlags, clicks: event.clickCount)
    }

    override func mouseDragged(with event: NSEvent) {
        guard let owner else { return }
        model.pointerMoved(toGlobal: owner.globalPoint(of: event), flags: event.modifierFlags)
    }

    override func mouseUp(with event: NSEvent) {
        guard let owner else { return }
        model.pointerReleased(atGlobal: owner.globalPoint(of: event), flags: event.modifierFlags)
    }

    override func rightMouseDown(with event: NSEvent) {
        guard let owner else { return }
        model.endTyping()
        model.secondaryPressed(atGlobal: owner.globalPoint(of: event))
    }
}
