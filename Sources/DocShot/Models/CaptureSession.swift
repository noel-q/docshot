import CoreGraphics
import Foundation

/// How a finished capture was asked for.
public enum CaptureFinish: Equatable, Sendable {
    /// Letting go, Return, Space or `: the shortcut that was pressed decides what happens.
    case shortcut
    case copy, save, float, edit
}

/// A key the capture screen understands.
public enum CaptureKey: Equatable, Sendable {
    case escape, returnKey, tab, space, delete, left, right, up, down
    case character(Character)

    /// - Parameter characters: what the key types, with Shift but no other modifier applied.
    public init?(keyCode: UInt16, characters: String?) {
        switch keyCode {
        case 53: self = .escape
        case 36, 76: self = .returnKey
        case 48: self = .tab
        case 49: self = .space
        case 51, 117: self = .delete
        case 123: self = .left
        case 124: self = .right
        case 125: self = .down
        case 126: self = .up
        default:
            guard let character = characters?.lowercased().first else { return nil }
            self = .character(character)
        }
    }
}

/// One press of the capture shortcut, from the frozen screen to a finished region or a cancel.
/// It holds no pixels and knows no views, so every rule about keys and dragging is tested
/// directly. All coordinates are the frozen desktop's pixels, from its top left.
public struct CaptureSession: Sendable {
    public struct Setup: Equatable, Sendable {
        public var desktop: CGRect
        public var displays: [CGRect]
        /// Front to back, so the first one under the pointer is the one that is seen.
        public var windows: [CGRect]
        /// Pixels per screen point, so handles and small movements feel the same everywhere.
        public var unit: CGFloat

        public init(desktop: CGRect, displays: [CGRect], windows: [CGRect], unit: CGFloat) {
            self.desktop = desktop
            self.displays = displays
            self.windows = windows
            self.unit = unit
        }
    }

    public enum Outcome: Equatable, Sendable {
        /// `window` is the clicked window's place in `Setup.windows`, when the region is exactly
        /// one window.
        case done(CaptureFinish, region: CGRect, window: Int?)
        case cancelled
    }

    private enum Drag: Equatable, Sendable {
        case newRegion(start: CGPoint, last: CGPoint)
        case moveRegion(last: CGPoint, from: CGRect)
        case sizeRegion(RegionHandle, start: CGPoint, from: CGRect)
        case draw(start: CGPoint)
        case mark(MarkDrag)
    }

    public private(set) var setup: Setup
    public private(set) var tool: AnnotationTool = .region
    public private(set) var region: CGRect?
    /// The window under the pointer, which a click takes.
    public private(set) var hover: CGRect?
    public private(set) var marks: [AnnotationItem] = []
    /// The mark being drawn. It joins `marks` when the button is let go.
    public private(set) var draft: AnnotationItem?
    public private(set) var selectedID: UUID?
    /// The options for the next mark.
    public private(set) var style: MarkStyle
    /// Leaves the region open to adjust and draw on when the button is let go.
    public var keepsRegion: Bool
    public private(set) var pointer: CGPoint
    /// Where text is being typed; the view shows a text field there.
    public private(set) var typingAt: CGPoint?
    /// The text being changed, when typing started on one that exists.
    public private(set) var typingOver: UUID?
    public private(set) var outcome: Outcome?

    /// Which colour the eyedropper sets.
    private var eyedropperTarget = MarkColour.main
    private var toolBeforeEyedropper = AnnotationTool.region
    private var drag: Drag?
    private var pickedWindow: Int?
    private var undoStack: [[AnnotationItem]] = []
    private var redoStack: [[AnnotationItem]] = []
    private var styleGroup: String?
    /// Marks from the capture before, for `bringBack`.
    private let previous: [AnnotationItem]

    public init(
        setup: Setup, pointer: CGPoint, keepsRegion: Bool = false, style: MarkStyle = MarkStyle(),
        previous: [AnnotationItem] = []
    ) {
        self.setup = setup
        self.pointer = pointer
        self.keepsRegion = keepsRegion
        self.style = style
        self.previous = previous
        updateHover()
    }

    /// The screen was frozen again, or another desktop came to the front.
    public mutating func refreeze(_ setup: Setup) {
        self.setup = setup
        pickedWindow = nil
        region = region.flatMap { CaptureGeometry.clipped($0, to: setup.desktop) }
        updateHover()
    }

    public var isDragging: Bool { drag != nil }
    public var isDrawingRegion: Bool {
        if case .newRegion = drag { return true }
        return false
    }
    public var isTurning: Bool {
        if case .mark(.turn) = drag { return true }
        return false
    }
    /// A region that is open to adjust: its handles and the finishing buttons show.
    public var hasOpenRegion: Bool { region != nil && !isDrawingRegion }

    public var selected: AnnotationItem? { marks.first { $0.id == selectedID } }

    /// The kind of mark whose options to show: the selected one's, otherwise the active tool's.
    public var styledTool: AnnotationTool? {
        let active = tool == .eyedropper ? toolBeforeEyedropper : tool
        return selected?.tool ?? (active.drawsMarks ? active : nil)
    }
    public var shownStyle: MarkStyle { selected?.style ?? style }
    public var canUndo: Bool { !undoStack.isEmpty }
    public var canRedo: Bool { !redoStack.isEmpty }
    public var canBringBack: Bool { marks.isEmpty && !previous.isEmpty }

    /// The display the pointer is on.
    public var activeDisplay: CGRect { setup.displays.first { $0.contains(pointer) } ?? setup.desktop }

    private var clickDistance: CGFloat { 5 * setup.unit }
    private var grabDistance: CGFloat { MarkDrag.grabDistance * setup.unit }

    // MARK: Pointer

    public mutating func press(at point: CGPoint, modifiers: CaptureModifiers = []) {
        guard outcome == nil, drag == nil, typingAt == nil else { return }
        pointer = point
        switch tool {
        case .region: return pressRegion(at: point)
        // The view reads the colour from the picture; there are no pixels here.
        case .eyedropper: return
        default: break
        }
        if tool == .select || !modifiers.contains(.command),
           let start = MarkDrag.begin(at: point, tool: tool, marks: marks, selectedID: selectedID, unit: setup.unit) {
            selectedID = start.original.id
            drag = .mark(start)
            return
        }
        selectedID = nil
        switch tool {
        case .text:
            typingAt = point
        case .step:
            let step = AnnotationItem.step(at: point, style: style)
            commit(marks + [step])
            selectedID = step.id
        default:
            draft = AnnotationItem.started(with: tool, at: point, style: style)
            if draft != nil { drag = .draw(start: point) }
        }
    }

    public mutating func move(to point: CGPoint, modifiers: CaptureModifiers = []) {
        guard outcome == nil else { return }
        pointer = point
        let constrained = modifiers.contains(.shift)
        switch drag {
        case nil:
            updateHover()
        case .newRegion(let start, let last):
            if modifiers.contains(.carry), let now = region {
                // The region is carried along instead of resized, and its start corner with it.
                let next = CaptureGeometry.moved(now, dx: point.x - last.x, dy: point.y - last.y, within: setup.desktop)
                region = next
                drag = .newRegion(
                    start: CGPoint(x: start.x + next.minX - now.minX, y: start.y + next.minY - now.minY), last: point
                )
            } else {
                let corner = constrained ? CaptureGeometry.squareCorner(from: start, to: point, inside: setup.desktop) : point
                region = CaptureGeometry.clipped(CaptureGeometry.rect(from: start, to: corner), to: setup.desktop)
                drag = .newRegion(start: start, last: point)
            }
        case .moveRegion(let last, let from):
            guard let now = region else { return }
            region = CaptureGeometry.moved(now, dx: point.x - last.x, dy: point.y - last.y, within: setup.desktop)
            drag = .moveRegion(last: point, from: from)
        case .sizeRegion(let handle, let start, let from):
            // Keeps the handle's offset from the pointer, so taking it off centre is no jump.
            let corner = handle.point(on: from)
            let target = CGPoint(x: corner.x + point.x - start.x, y: corner.y + point.y - start.y)
            region = CaptureGeometry.clipped(CaptureGeometry.resized(from, handle: handle, to: target), to: setup.desktop) ?? region
        case .draw(let start):
            draft = draft?.drawn(from: start, to: point, constrained: constrained)
        case .mark(let markDrag):
            replace(markDrag.dragged(to: point, constrained: constrained))
        }
    }

    public mutating func release(at point: CGPoint, modifiers: CaptureModifiers = []) {
        guard outcome == nil, let ending = drag else { return }
        move(to: point, modifiers: modifiers)
        drag = nil
        switch ending {
        case .newRegion:
            if region.map({ $0.width < clickDistance && $0.height < clickDistance }) ?? true {
                pickedWindow = windowIndex(at: point)
                region = pickedWindow.flatMap { clippedWindow($0) }
            }
            hover = nil
            if region != nil, !keepsRegion, !modifiers.contains(.option) {
                finish(.shortcut)
            } else {
                updateHover()
            }
        case .moveRegion(_, let from), .sizeRegion(_, _, let from):
            if region != from { pickedWindow = nil }
        case .draw:
            guard let mark = draft else { return }
            draft = nil
            guard !mark.isStray(within: clickDistance) else { return }
            commit(marks + [mark])
            selectedID = mark.id
        case .mark(let markDrag):
            // The drag changed the mark live; undo has to go back to how it was before.
            let now = marks
            replace(markDrag.original)
            if marks != now { commit(now) }
        }
    }

    /// Right-click removes the mark under it, then an open region, and otherwise cancels.
    public mutating func pressSecondary(at point: CGPoint) {
        guard outcome == nil, typingAt == nil else { return }
        if drag != nil { return abandonDrag() }
        if let mark = marks.last(where: { $0.contains(point, tolerance: grabDistance) }) {
            remove(mark.id)
        } else if region != nil {
            clearRegion()
        } else {
            cancel()
        }
    }

    /// What a press at the pointer would act on, for the cursor.
    public enum PointerTarget: Equatable, Sendable {
        case mark(CanvasPointerTarget)
        case region
        case regionHandle(RegionHandle)
    }

    public var pointerTarget: PointerTarget {
        if tool == .region {
            guard let region else { return .mark(.none) }
            if let handle = regionHandle(at: pointer) { return .regionHandle(handle) }
            return region.contains(pointer) ? .region : .mark(.none)
        }
        if tool == .eyedropper { return .mark(.none) }
        let start = MarkDrag.begin(at: pointer, tool: tool, marks: marks, selectedID: selectedID, unit: setup.unit)
        return .mark(start?.pointerTarget ?? .none)
    }

    // MARK: Keys

    /// Returns true when the key meant something here.
    @discardableResult
    public mutating func key(_ key: CaptureKey, modifiers: CaptureModifiers = []) -> Bool {
        guard outcome == nil, typingAt == nil else { return false }
        if modifiers.contains(.command) {
            guard case .character(let letter) = key else { return false }
            switch letter {
            case ">": return stepTextSize(larger: true)
            case "<": return stepTextSize(larger: false)
            case "z":
                if modifiers.contains(.shift) { redo() } else { undo() }
                return true
            case "y":
                redo()
                return true
            case "c": return finish(.copy)
            case "s": return finish(.save)
            case "f": return finish(.float)
            case "e": return finish(.edit)
            default: return false
            }
        }
        guard !modifiers.contains(.option) else { return false }

        let step: CGFloat = modifiers.contains(.shift) ? 10 : 1
        switch key {
        case .escape: escape()
        case .returnKey: return finish(.shortcut)
        case .tab: setTool(.region)
        case .space:
            // During a drag Space carries the region along; the view passes that as a modifier.
            guard drag == nil else { return true }
            return take(setup.desktop)
        case .delete:
            if let selectedID { remove(selectedID) } else if region != nil { clearRegion() }
        case .left: return nudge(-step, 0)
        case .right: return nudge(step, 0)
        case .up: return nudge(0, -step)
        case .down: return nudge(0, step)
        case .character("`"): return take(activeDisplay)
        case .character("["): return changeSize(larger: false)
        case .character("]"): return changeSize(larger: true)
        case .character("g"): bringBack()
        case .character(let letter):
            guard let tool = AnnotationTool.tool(forKey: String(letter)) else { return false }
            setTool(tool)
        }
        return true
    }

    /// Takes a whole display or the whole desktop.
    private mutating func take(_ area: CGRect) -> Bool {
        abandonDrag()
        region = CaptureGeometry.clipped(area, to: setup.desktop)
        pickedWindow = nil
        return finish(.shortcut)
    }

    /// - Parameter target: which colour the eyedropper sets.
    public mutating func setTool(_ new: AnnotationTool, target: MarkColour = .main) {
        abandonDrag()
        if new == .eyedropper {
            if tool != .eyedropper { toolBeforeEyedropper = tool }
            eyedropperTarget = target
        } else if new != .select {
            selectedID = nil
        }
        tool = new
        updateHover()
    }

    /// The eyedropper found a colour: use it and go back to the tool before.
    public mutating func picked(_ colour: CodableColor) {
        guard tool == .eyedropper else { return }
        let target = eyedropperTarget
        setStyle { target.set(colour, in: &$0) }
        leaveEyedropper()
    }

    private mutating func leaveEyedropper() {
        tool = toolBeforeEyedropper
        updateHover()
    }

    // MARK: Options

    /// Sets the options for the next mark, and for the selected one. Changes that share a
    /// `group`, such as one drag of a slider, undo together.
    public mutating func setStyle(group: String? = nil, _ change: (inout MarkStyle) -> Void) {
        change(&style)
        guard let mark = selected, drag == nil else { return }
        var new = mark.style
        change(&new)
        let restyled = mark.restyled(new, maxX: setup.desktop.maxX)
        guard restyled != mark else { return }
        if group != nil, group == styleGroup {
            replace(restyled)
        } else {
            commit(marks.map { $0.id == mark.id ? restyled : $0 })
            styleGroup = group
        }
    }

    private mutating func changeSize(larger: Bool) -> Bool {
        guard let limit = styledTool?.sizeLimit else { return false }
        var new = shownStyle
        new.step(limit, larger: larger)
        setStyle { $0[limit] = new[limit] }
        return true
    }

    /// For the text being typed, the selected text or the next one. False for anything else.
    @discardableResult
    public mutating func stepTextSize(larger: Bool) -> Bool {
        guard styledTool == .text else { return false }
        let size = MarkStyle.nextTextSize(after: shownStyle.fontSize, larger: larger)
        setStyle { $0.fontSize = size }
        return true
    }

    // MARK: Text

    /// Ends typing. Clearing a text that exists removes it.
    public mutating func finishText(_ text: String) {
        guard let at = typingAt else { return }
        // Its style may have changed while typing, so take the mark as it is now.
        let over = marks.first { $0.id == typingOver }
        typingAt = nil
        typingOver = nil
        let isEmpty = text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        if let over {
            guard case .text(_, let old, _) = over.type else { return }
            if isEmpty {
                remove(over.id)
            } else if text != old {
                let reworded = over.reworded(text, maxX: setup.desktop.maxX)
                commit(marks.map { $0.id == over.id ? reworded : $0 })
            }
        } else if !isEmpty {
            let mark = AnnotationItem.text("", in: CGRect(origin: at, size: CGSize(width: 1, height: 1)), style: style)
                .reworded(text, maxX: setup.desktop.maxX)
            commit(marks + [mark])
            selectedID = mark.id
        }
    }

    /// Leaves the text as it was, for when nothing on screen is holding what was typed.
    public mutating func abandonTyping() {
        typingAt = nil
        typingOver = nil
    }

    /// Opens a text again, as double-clicking it does: any text with the select tool, otherwise
    /// only the one just drawn.
    @discardableResult
    public mutating func editText(at point: CGPoint) -> Bool {
        guard outcome == nil, typingAt == nil,
              let hit = marks.last(where: { $0.contains(point, tolerance: grabDistance) }),
              hit.tool == .text, tool == .select || hit.id == selectedID else { return false }
        drag = nil
        selectedID = hit.id
        typingAt = hit.boundingBox.origin
        typingOver = hit.id
        return true
    }

    // MARK: Undo, and carrying on from another capture

    public mutating func undo() { step(from: \.undoStack, to: \.redoStack) }
    public mutating func redo() { step(from: \.redoStack, to: \.undoStack) }

    public var history: MarkHistory { MarkHistory(marks: marks, undo: undoStack, redo: redoStack) }

    /// Carries on from a finished capture, with every mark and its history, to choose the region
    /// again.
    public mutating func resume(_ history: MarkHistory) {
        marks = history.marks
        undoStack = history.undo
        redoStack = history.redo
        region = nil
        setTool(.region)
    }

    /// Puts the last capture's marks on this one, as one step that can be undone.
    public mutating func bringBack() {
        if canBringBack { commit(previous.map { $0.duplicated() }) }
    }

    @discardableResult
    public mutating func finish(_ how: CaptureFinish) -> Bool {
        guard let region, outcome == nil, drag == nil else { return false }
        outcome = .done(how, region: region, window: pickedWindow)
        return true
    }

    public mutating func cancel() { outcome = .cancelled }

    // MARK: Inside

    private mutating func pressRegion(at point: CGPoint) {
        if let region {
            if let handle = regionHandle(at: point) {
                drag = .sizeRegion(handle, start: point, from: region)
                return
            }
            if region.contains(point) {
                drag = .moveRegion(last: point, from: region)
                return
            }
        }
        region = nil
        pickedWindow = nil
        drag = .newRegion(start: point, last: point)
    }

    private func regionHandle(at point: CGPoint) -> RegionHandle? {
        guard let region else { return nil }
        return RegionHandle.allCases
            .map { (handle: $0, distance: CaptureGeometry.distance($0.point(on: region), point)) }
            .filter { $0.distance <= grabDistance }
            .min { $0.distance < $1.distance }?.handle
    }

    private func windowIndex(at point: CGPoint) -> Int? { setup.windows.firstIndex { $0.contains(point) } }

    private func clippedWindow(_ index: Int) -> CGRect? { CaptureGeometry.clipped(setup.windows[index], to: setup.desktop) }

    private mutating func updateHover() {
        hover = tool == .region && region == nil ? windowIndex(at: pointer).flatMap { clippedWindow($0) } : nil
    }

    private mutating func clearRegion() {
        region = nil
        pickedWindow = nil
        updateHover()
    }

    /// Escape goes back one step at a time.
    private mutating func escape() {
        if drag != nil {
            abandonDrag()
        } else if tool == .eyedropper {
            leaveEyedropper()
        } else if selectedID != nil {
            selectedID = nil
        } else if region != nil {
            clearRegion()
        } else {
            cancel()
        }
    }

    private mutating func abandonDrag() {
        guard let ending = drag else { return }
        drag = nil
        draft = nil
        switch ending {
        case .newRegion: region = nil
        case .moveRegion(_, let from), .sizeRegion(_, _, let from): region = from
        case .mark(let markDrag): replace(markDrag.original)
        case .draw: break
        }
        updateHover()
    }

    private mutating func nudge(_ dx: CGFloat, _ dy: CGFloat) -> Bool {
        if var mark = selected {
            mark.translate(by: CGSize(width: dx, height: dy))
            commit(marks.map { $0.id == mark.id ? mark : $0 })
        } else if let region {
            self.region = CaptureGeometry.moved(region, dx: dx, dy: dy, within: setup.desktop)
            pickedWindow = nil
        } else {
            return false
        }
        return true
    }

    private mutating func remove(_ id: UUID) {
        commit(marks.filter { $0.id != id })
        if selectedID == id { selectedID = nil }
    }

    private mutating func replace(_ mark: AnnotationItem) {
        if let index = marks.firstIndex(where: { $0.id == mark.id }) { marks[index] = mark }
    }

    private mutating func commit(_ new: [AnnotationItem]) {
        styleGroup = nil
        undoStack.append(marks)
        redoStack = []
        marks = new
    }

    private mutating func step(
        from: WritableKeyPath<CaptureSession, [[AnnotationItem]]>, to: WritableKeyPath<CaptureSession, [[AnnotationItem]]>
    ) {
        guard drag == nil, let restored = self[keyPath: from].popLast() else { return }
        styleGroup = nil
        self[keyPath: to].append(marks)
        marks = restored
        if selected == nil { selectedID = nil }
    }
}
