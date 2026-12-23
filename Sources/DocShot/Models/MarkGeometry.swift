import CoreGraphics
import Foundation

// The rules for turning, holding, drawing and restyling marks. The editor and the capture screen
// both use these, and none of them needs a view, so they are tested directly.

extension AnnotationItem {
    /// The tool that draws this kind of mark; also its kind, for the options it has.
    public var tool: AnnotationTool {
        switch type {
        case .arrow: return .arrow
        case .rectangle: return .rectangle
        case .ellipse: return .ellipse
        case .text: return .text
        case .highlighter: return .highlighter
        case .redaction: return .redaction
        case .line: return .line
        case .pen: return .pen
        case .step: return .step
        case .blur: return .blur
        case .pixelate: return .pixelate
        }
    }

    public var textFace: TextFace { TextFace(bold: extras.bold, italic: extras.italic) }

    /// A step's disc grows with the line width.
    public var stepRadius: CGFloat { 12 * extras.scale + strokeWidth * 2 }

    /// A freehand stroke. Handwriting puts strokes close together, so the last one is never
    /// picked up while its tool is still active.
    public var isFreehand: Bool {
        switch type {
        case .pen, .highlighter: return true
        default: return false
        }
    }

    // MARK: Turning

    public var canTurn: Bool {
        switch type {
        case .rectangle, .ellipse, .redaction, .blur, .pixelate, .text: return true
        case .arrow, .line, .pen, .highlighter, .step: return false
        }
    }

    /// `point` turned about `centre` by an angle in radians, clockwise on screen.
    static func turned(_ point: CGPoint, about centre: CGPoint, by angle: CGFloat) -> CGPoint {
        guard angle != 0 else { return point }
        let x = point.x - centre.x, y = point.y - centre.y
        return CGPoint(
            x: centre.x + x * cos(angle) - y * sin(angle),
            y: centre.y + x * sin(angle) + y * cos(angle)
        )
    }

    private var centre: CGPoint {
        let box = boundingBox
        return CGPoint(x: box.midX, y: box.midY)
    }

    /// Where a point on screen falls on the mark before it was turned.
    func unturned(_ point: CGPoint) -> CGPoint {
        Self.turned(point, about: centre, by: -rotation)
    }

    /// The box's corners as they are on screen, clockwise from its own top left.
    public var corners: [CGPoint] {
        let box = editFrame ?? boundingBox
        let middle = CGPoint(x: box.midX, y: box.midY)
        return [
            CGPoint(x: box.minX, y: box.minY), CGPoint(x: box.maxX, y: box.minY),
            CGPoint(x: box.maxX, y: box.maxY), CGPoint(x: box.minX, y: box.maxY),
        ].map { Self.turned($0, about: middle, by: rotation) }
    }

    /// The upright box round the mark once it is turned.
    public var turnedExtent: CGRect { Self.extent(of: corners) }

    /// Everything the mark may paint: its line's width, arrowheads and shadow as well.
    public var paintedExtent: CGRect {
        let margin = strokeWidth * 5 + 20
        return turnedExtent.insetBy(dx: -margin, dy: -margin)
    }

    /// The turning handle stands above the mark, or below it when that would be off the top.
    func turnHandle(unit: CGFloat) -> CGPoint {
        let box = boundingBox, gap = 28 * unit
        let above = Self.turned(CGPoint(x: box.midX, y: box.minY - gap), about: centre, by: rotation)
        guard above.y < 8 * unit else { return above }
        return Self.turned(CGPoint(x: box.midX, y: box.maxY + gap), about: centre, by: rotation)
    }

    /// This mark turned to an angle. It settles on level when it is close, or with `inSteps` on
    /// every 15 degrees.
    public func turned(to angle: CGFloat, inSteps: Bool) -> AnnotationItem {
        guard canTurn, angle.isFinite else { return self }
        let quarter = CGFloat.pi / 2, step = CGFloat.pi / 12, near = CGFloat.pi / 60, full = CGFloat.pi * 2
        let level = (angle / quarter).rounded() * quarter
        var settled = angle
        if inSteps {
            settled = (angle / step).rounded() * step
        } else if abs(angle - level) < near {
            settled = level
        }
        settled = settled.truncatingRemainder(dividingBy: full)
        if settled < 0 { settled += full }
        var item = self
        // A whole turn is no turn, whatever rounding is left over.
        item.rotation = full - settled < 0.000_001 ? 0 : settled
        return item
    }

    /// This mark turned by dragging from `press` to `point` round its centre.
    public func turned(from press: CGPoint, to point: CGPoint, inSteps: Bool) -> AnnotationItem {
        let middle = centre
        let before = atan2(press.y - middle.y, press.x - middle.x)
        let after = atan2(point.y - middle.y, point.x - middle.x)
        return turned(to: rotation + after - before, inSteps: inSteps)
    }

    // MARK: Holding the mark just drawn

    /// Whether a press moves this mark while its own tool is still active, instead of drawing
    /// the next one. An outline is held by its edge only, so there is room to draw inside it.
    public func isGripped(at point: CGPoint, tolerance: CGFloat) -> Bool {
        guard !isFreehand, contains(point, tolerance: tolerance) else { return false }
        let isEllipse: Bool
        switch type {
        case .rectangle: isEllipse = false
        case .ellipse: isEllipse = true
        default: return true
        }
        guard style.shape == .outline else { return true }
        let box = boundingBox, inside = unturned(point), reach = tolerance + strokeWidth / 2
        let halfWidth = box.width / 2 - reach, halfHeight = box.height / 2 - reach
        guard halfWidth > 0, halfHeight > 0 else { return true }
        let x = abs(inside.x - box.midX) / halfWidth, y = abs(inside.y - box.midY) / halfHeight
        return isEllipse ? x * x + y * y >= 1 : max(x, y) >= 1
    }

    // MARK: Drawing

    /// The start of a mark drawn by dragging. Nil for tools that draw nothing, and for text and
    /// steps, which a single press places.
    public static func started(with tool: AnnotationTool, at point: CGPoint, style: MarkStyle) -> AnnotationItem? {
        let empty = CGRect(origin: point, size: .zero)
        let type: AnnotationType
        switch tool {
        case .arrow: type = .arrow(start: point, end: point)
        case .line: type = .line(start: point, end: point)
        case .rectangle: type = .rectangle(rect: empty, isFilled: style.isFilled)
        case .ellipse: type = .ellipse(rect: empty, isFilled: style.isFilled)
        case .pen: type = .pen(points: [point])
        case .highlighter: type = .highlighter(points: [point])
        case .redaction: return AnnotationItem(type: .redaction(rect: empty), color: .black, strokeWidth: 0)
        case .blur: type = .blur(rect: empty)
        case .pixelate: type = .pixelate(rect: empty)
        case .text, .step, .select, .crop, .eyedropper: return nil
        }
        return AnnotationItem(type: type, color: style.colour, strokeWidth: style.width, extras: style.extras)
    }

    public static func step(at point: CGPoint, style: MarkStyle) -> AnnotationItem {
        AnnotationItem(type: .step(centre: point), color: style.colour, strokeWidth: style.width, extras: style.extras)
    }

    public static func text(_ text: String, in rect: CGRect, style: MarkStyle) -> AnnotationItem {
        AnnotationItem(
            type: .text(rect: rect, text: text, fontSize: style.fontSize), color: style.colour,
            strokeWidth: style.width, textFill: style.textFill, textBorder: style.textBorder, extras: style.extras
        )
    }

    /// The mark being drawn, once the pointer reaches `point`. `constrained` (Shift) makes boxes
    /// square and turns lines to the nearest 45 degrees.
    public func drawn(from start: CGPoint, to point: CGPoint, constrained: Bool) -> AnnotationItem {
        var item = self
        let end = constrained ? CaptureGeometry.snappedTo45(from: start, to: point) : point
        let corner = constrained ? CaptureGeometry.squareCorner(from: start, to: point) : point
        let box = CaptureGeometry.rect(from: start, to: corner)
        switch type {
        case .arrow: item.type = .arrow(start: start, end: end)
        case .line: item.type = .line(start: start, end: end)
        case .pen(let points): item.type = .pen(points: constrained ? [start, end] : points + [point])
        case .highlighter(let points): item.type = .highlighter(points: constrained ? [start, end] : points + [point])
        case .rectangle(_, let isFilled): item.type = .rectangle(rect: box, isFilled: isFilled)
        case .ellipse(_, let isFilled): item.type = .ellipse(rect: box, isFilled: isFilled)
        case .redaction: item.type = .redaction(rect: box)
        case .blur: item.type = .blur(rect: box)
        case .pixelate: item.type = .pixelate(rect: box)
        case .text, .step: break
        }
        return item
    }

    /// Too small to have been meant: a press that barely moved.
    func isStray(within distance: CGFloat) -> Bool {
        let size: CGSize
        switch type {
        case .arrow(let start, let end), .line(let start, let end):
            size = CGSize(width: abs(end.x - start.x), height: abs(end.y - start.y))
        case .pen(let points), .highlighter(let points):
            size = Self.extent(of: points).size
        default:
            size = boundingBox.size
        }
        return max(size.width, size.height) < distance
    }

    // MARK: Options

    /// Every option as this mark has it.
    public var style: MarkStyle {
        var style = MarkStyle()
        style.colour = color
        style.width = strokeWidth
        style.textFill = textFill
        style.textBorder = textBorder
        style.extras = extras
        switch type {
        case .rectangle(_, let isFilled), .ellipse(_, let isFilled): style.isFilled = isFilled
        case .text(_, _, let fontSize): style.fontSize = fontSize
        default: break
        }
        return style
    }

    /// This mark with new options, taking only those its kind has. Text that sat on one line
    /// still does afterwards, never past `maxX`, and its top left corner stays put on screen.
    public func restyled(_ style: MarkStyle, maxX: CGFloat) -> AnnotationItem {
        var item = self
        item.extras = style.extras
        switch type {
        case .redaction:
            return self
        case .blur, .pixelate:
            return item
        case .rectangle(let rect, _):
            item.type = .rectangle(rect: rect, isFilled: style.isFilled)
        case .ellipse(let rect, _):
            item.type = .ellipse(rect: rect, isFilled: style.isFilled)
        case .text(let rect, let text, let oldSize):
            item.textFill = style.textFill
            item.textBorder = style.textBorder
            let fitted = refitted(rect, text: text, oldSize: oldSize, in: item, newSize: style.fontSize, maxX: maxX)
            item.type = .text(rect: fitted, text: text, fontSize: style.fontSize)
            item.keepTopLeft(of: self)
        case .arrow, .line, .pen, .highlighter, .step:
            break
        }
        item.color = style.colour
        item.strokeWidth = style.width
        return item
    }

    private func refitted(
        _ rect: CGRect, text: String, oldSize: CGFloat, in new: AnnotationItem, newSize: CGFloat, maxX: CGFloat
    ) -> CGRect {
        guard TextBoxLayout.fitsOnOneLine(rect: rect, text: text, fontSize: oldSize, boxed: isBoxedText, face: textFace) else {
            return rect
        }
        var start = DisplayGeometry.normalizeRect(rect)
        let oldWidth = TextBoxLayout.oneLineWidth(text, fontSize: oldSize, boxed: isBoxedText, face: textFace)
        // A box that hugged its text goes on hugging it, so smaller text gets a smaller box.
        if abs(start.width - oldWidth) <= 1 { start.size.width = 1 }
        return TextBoxLayout.fittedRect(
            rect: start, text: text, fontSize: newSize, boxed: new.isBoxedText, maxX: maxX, face: new.textFace
        )
    }

    /// This text box with new words, widened so they sit on one line.
    public func reworded(_ words: String, maxX: CGFloat) -> AnnotationItem {
        guard case .text(let rect, _, let fontSize) = type else { return self }
        var item = self
        let fitted = TextBoxLayout.fittedRect(
            rect: rect, text: words, fontSize: fontSize, boxed: isBoxedText, maxX: maxX, face: textFace
        )
        item.type = .text(rect: fitted, text: words, fontSize: fontSize)
        item.keepTopLeft(of: self)
        return item
    }

    /// A turned box that changes size turns about a new centre, which would carry its corner
    /// away; this puts the corner back.
    private mutating func keepTopLeft(of old: AnnotationItem) {
        guard rotation != 0 else { return }
        let before = old.corners[0], after = corners[0]
        translate(by: CGSize(width: before.x - after.x, height: before.y - after.y))
    }

    // MARK: Copies

    /// The same mark as a new one, for bringing drawings onto another capture.
    public func duplicated() -> AnnotationItem {
        AnnotationItem(
            type: type, color: color, strokeWidth: strokeWidth, textFill: textFill,
            textBorder: textBorder, rotation: rotation, extras: extras
        )
    }

    /// The mark at another resolution, for a display with fewer pixels per point.
    public func scaled(by factor: CGFloat) -> AnnotationItem {
        guard factor != 1 else { return self }
        func scalePoint(_ p: CGPoint) -> CGPoint { CGPoint(x: p.x * factor, y: p.y * factor) }
        func scaleBox(_ r: CGRect) -> CGRect { DisplayGeometry.scaleRect(r, scale: factor) }
        var item = self
        item.strokeWidth = strokeWidth * factor
        item.extras.cornerRadius = extras.cornerRadius * factor
        item.extras.strength = extras.strength * factor
        item.extras.scale = extras.scale * factor
        switch type {
        case .arrow(let start, let end): item.type = .arrow(start: scalePoint(start), end: scalePoint(end))
        case .line(let start, let end): item.type = .line(start: scalePoint(start), end: scalePoint(end))
        case .rectangle(let rect, let isFilled): item.type = .rectangle(rect: scaleBox(rect), isFilled: isFilled)
        case .ellipse(let rect, let isFilled): item.type = .ellipse(rect: scaleBox(rect), isFilled: isFilled)
        case .text(let rect, let text, let size): item.type = .text(rect: scaleBox(rect), text: text, fontSize: size * factor)
        case .highlighter(let points): item.type = .highlighter(points: points.map { scalePoint($0) })
        case .pen(let points): item.type = .pen(points: points.map { scalePoint($0) })
        case .redaction(let rect): item.type = .redaction(rect: scaleBox(rect))
        case .blur(let rect): item.type = .blur(rect: scaleBox(rect))
        case .pixelate(let rect): item.type = .pixelate(rect: scaleBox(rect))
        case .step(let centre): item.type = .step(centre: scalePoint(centre))
        }
        return item
    }
}

extension Sequence where Element == AnnotationItem {
    /// Which step a mark is, counting from 1. Steps are numbered in the order they were placed,
    /// so deleting one closes the gap. Nil for a mark that is not among them, or not a step.
    public func stepNumber(of id: UUID) -> Int? {
        var number = 0
        for item in self {
            guard case .step = item.type else { continue }
            number += 1
            if item.id == id { return number }
        }
        return nil
    }
}

/// Keys held during a press or a drag on marks and regions.
public struct CaptureModifiers: OptionSet, Sendable {
    public let rawValue: Int
    public init(rawValue: Int) { self.rawValue = rawValue }

    /// Squares, 45 degree lines, 15 degree turns, and ten times the distance for the arrow keys.
    public static let shift = CaptureModifiers(rawValue: 1)
    /// Draws a new mark even on top of the one just drawn; with a letter, a shortcut.
    public static let command = CaptureModifiers(rawValue: 2)
    /// Leaves the region open when the button is let go.
    public static let option = CaptureModifiers(rawValue: 4)
    /// Space or Control during a drag: carries the region along instead of resizing it.
    public static let carry = CaptureModifiers(rawValue: 8)
}

/// What a drag on an existing mark does, decided at the press.
public enum MarkDrag: Equatable, Sendable {
    case move(start: CGPoint, from: AnnotationItem)
    case turn(start: CGPoint, from: AnnotationItem)
    case resize(AnnotationHandle, start: CGPoint, from: AnnotationItem)

    public var original: AnnotationItem {
        switch self {
        case .move(_, let from), .turn(_, let from), .resize(_, _, let from): return from
        }
    }

    public var start: CGPoint {
        switch self {
        case .move(let start, _), .turn(let start, _), .resize(_, let start, _): return start
        }
    }

    /// What the press landed on, for the cursor.
    public var pointerTarget: CanvasPointerTarget {
        switch self {
        case .move(_, let from): return .body(from.id)
        case .turn(_, let from): return .handle(from.id, .turn)
        case .resize(let handle, _, let from): return .handle(from.id, handle)
        }
    }

    /// The name of the undo step.
    public var actionName: String {
        switch self {
        case .move: return "Move Annotation"
        case .turn: return "Turn Annotation"
        case .resize(let handle, _, _): return handle.isArrowEnd ? "Move Arrow End" : "Resize Annotation"
        }
    }

    /// How close a press must be to a handle or a line, in screen points.
    public static let grabDistance: CGFloat = 8

    /// What a press does to the marks already there, or nil when it should draw a new one (or,
    /// with the select tool, clear the selection). `unit` is image pixels per screen point.
    ///
    /// The select tool picks up any mark. A drawing tool only adjusts the mark it has just
    /// drawn, which is still selected, and never a freehand stroke.
    public static func begin(
        at point: CGPoint, tool: AnnotationTool, marks: [AnnotationItem], selectedID: UUID?, unit: CGFloat
    ) -> MarkDrag? {
        let tolerance = grabDistance * unit
        let selected = marks.first { $0.id == selectedID }
        if let selected, tool == .select || !selected.isFreehand,
           let handle = selected.handle(at: point, tolerance: tolerance, unit: unit) {
            return handle == .turn ? .turn(start: point, from: selected) : .resize(handle, start: point, from: selected)
        }
        if tool == .select {
            return marks.last { $0.contains(point, tolerance: tolerance) }.map { MarkDrag.move(start: point, from: $0) }
        }
        guard let selected, selected.isGripped(at: point, tolerance: tolerance) else { return nil }
        return .move(start: point, from: selected)
    }

    /// The mark once the pointer reaches `point`.
    public func dragged(to point: CGPoint, constrained: Bool) -> AnnotationItem {
        switch self {
        case .move(let start, let from):
            var item = from
            item.translate(by: CGSize(width: point.x - start.x, height: point.y - start.y))
            return item
        case .turn(let start, let from):
            return start == point ? from : from.turned(from: start, to: point, inSteps: constrained)
        case .resize(let handle, let start, let from):
            return from.resized(handle, draggedFrom: start, to: point)
        }
    }
}

/// Everything drawn with its undo history, so a finished capture can be opened again.
public struct MarkHistory: Equatable, Sendable {
    public var marks: [AnnotationItem]
    /// Oldest first; the last is what one undo goes back to.
    public var undo: [[AnnotationItem]]
    /// The last is what one redo goes forward to.
    public var redo: [[AnnotationItem]]

    public init(marks: [AnnotationItem] = [], undo: [[AnnotationItem]] = [], redo: [[AnnotationItem]] = []) {
        self.marks = marks
        self.undo = undo
        self.redo = redo
    }

    /// The same history in another picture's pixels.
    public func moved(by offset: CGSize, scaledBy factor: CGFloat) -> MarkHistory {
        func convert(_ marks: [AnnotationItem]) -> [AnnotationItem] {
            marks.map { mark in
                var item = mark
                item.translate(by: offset)
                return item.scaled(by: factor)
            }
        }
        return MarkHistory(marks: convert(marks), undo: undo.map(convert), redo: redo.map(convert))
    }
}
