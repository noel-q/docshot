import Foundation
import CoreGraphics
import AppKit
import SwiftUI

public struct CodableColor: Codable, Equatable, Sendable {
    public var red: Double
    public var green: Double
    public var blue: Double
    public var alpha: Double
    
    public init(red: Double, green: Double, blue: Double, alpha: Double = 1.0) {
        self.red = red
        self.green = green
        self.blue = blue
        self.alpha = alpha
    }
    
    public init(_ color: Color) {
        if let components = NSColor(color).usingColorSpace(.sRGB) {
            self.red = Double(components.redComponent)
            self.green = Double(components.greenComponent)
            self.blue = Double(components.blueComponent)
            self.alpha = Double(components.alphaComponent)
        } else {
            self.red = 1; self.green = 0; self.blue = 0; self.alpha = 1
        }
    }
    
    public var swiftUIColor: Color {
        Color(red: red, green: green, blue: blue, opacity: alpha)
    }
    
    public var nsColor: NSColor {
        NSColor(srgbRed: CGFloat(red), green: CGFloat(green), blue: CGFloat(blue), alpha: CGFloat(alpha))
    }
    
    public static let red = CodableColor(red: 0.9, green: 0.2, blue: 0.2)
    public static let green = CodableColor(red: 0.2, green: 0.8, blue: 0.3)
    public static let blue = CodableColor(red: 0.2, green: 0.5, blue: 0.9)
    public static let yellow = CodableColor(red: 0.95, green: 0.8, blue: 0.1)
    public static let orange = CodableColor(red: 0.95, green: 0.5, blue: 0.1)
    public static let white = CodableColor(red: 1.0, green: 1.0, blue: 1.0)
    public static let black = CodableColor(red: 0.0, green: 0.0, blue: 0.0)
    public static let highlighterYellow = CodableColor(red: 1.0, green: 0.9, blue: 0.0, alpha: 0.4)
}

public enum AnnotationType: Codable, Equatable, Sendable {
    case arrow(start: CGPoint, end: CGPoint)
    case rectangle(rect: CGRect, isFilled: Bool)
    case ellipse(rect: CGRect, isFilled: Bool)
    case text(rect: CGRect, text: String, fontSize: CGFloat)
    case highlighter(points: [CGPoint])
    case redaction(rect: CGRect)
    case line(start: CGPoint, end: CGPoint)
    case pen(points: [CGPoint])
    case step(centre: CGPoint)
    case blur(rect: CGRect)
    case pixelate(rect: CGRect)
}

public struct AnnotationItem: Identifiable, Equatable, Sendable, Codable {
    public let id: UUID
    public var type: AnnotationType
    public var color: CodableColor
    public var strokeWidth: CGFloat
    /// Text boxes only: the colour behind the text, or nil for none (build 6).
    public var textFill: CodableColor?
    /// Text boxes only: a border in the text colour (build 6).
    public var textBorder: Bool
    /// Boxes and text only: how far the mark is turned about its centre, in radians, clockwise.
    public var rotation: CGFloat
    /// The options that came after build 7.
    public var extras: MarkExtras

    public init(
        id: UUID = UUID(),
        type: AnnotationType,
        color: CodableColor = .red,
        strokeWidth: CGFloat = 3.0,
        textFill: CodableColor? = nil,
        textBorder: Bool = false,
        rotation: CGFloat = 0,
        extras: MarkExtras = MarkExtras()
    ) {
        self.id = id
        self.type = type
        self.color = color
        self.strokeWidth = strokeWidth
        self.textFill = textFill
        self.textBorder = textBorder
        self.rotation = rotation
        self.extras = extras
    }

    private enum CodingKeys: String, CodingKey {
        case id, type, color, strokeWidth, textFill, textBorder, rotation, extras
    }

    /// Marks saved by build 5 and earlier have no text options, and those saved by build 7 and
    /// earlier no rotation or extras; they open with none.
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.id = try container.decode(UUID.self, forKey: .id)
        self.type = try container.decode(AnnotationType.self, forKey: .type)
        self.color = try container.decode(CodableColor.self, forKey: .color)
        self.strokeWidth = try container.decode(CGFloat.self, forKey: .strokeWidth)
        self.textFill = try container.decodeIfPresent(CodableColor.self, forKey: .textFill)
        self.textBorder = try container.decodeIfPresent(Bool.self, forKey: .textBorder) ?? false
        let savedRotation = try container.decodeIfPresent(CGFloat.self, forKey: .rotation) ?? 0
        self.rotation = savedRotation.isFinite ? savedRotation : 0
        self.extras = try container.decodeIfPresent(MarkExtras.self, forKey: .extras) ?? MarkExtras()
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(type, forKey: .type)
        try container.encode(color, forKey: .color)
        try container.encode(strokeWidth, forKey: .strokeWidth)
        try container.encodeIfPresent(textFill, forKey: .textFill)
        if textBorder {
            try container.encode(textBorder, forKey: .textBorder)
        }
        if rotation != 0 {
            try container.encode(rotation, forKey: .rotation)
        }
        if extras != MarkExtras() {
            try container.encode(extras, forKey: .extras)
        }
    }

    /// A text box drawn with a fill or a border gets padding round its text.
    public var isBoxedText: Bool { textFill != nil || textBorder }

    /// Bounding rectangle for selection hit-testing and dragging, before the mark is turned.
    public var boundingBox: CGRect {
        switch type {
        case .arrow(let start, let end), .line(let start, let end):
            let minX = min(start.x, end.x)
            let maxX = max(start.x, end.x)
            let minY = min(start.y, end.y)
            let maxY = max(start.y, end.y)
            return CGRect(x: minX, y: minY, width: max(maxX - minX, 10), height: max(maxY - minY, 10))
        case .rectangle(let rect, _), .ellipse(let rect, _), .redaction(let rect), .blur(let rect), .pixelate(let rect):
            return DisplayGeometry.normalizeRect(rect)
        case .step(let centre):
            let radius = stepRadius
            return CGRect(x: centre.x - radius, y: centre.y - radius, width: radius * 2, height: radius * 2)
        case .text(let rect, let text, let fontSize):
            return TextBoxLayout.frame(rect: rect, text: text, fontSize: fontSize, boxed: isBoxedText, face: textFace)
        case .highlighter(let points), .pen(let points):
            guard let first = points.first else { return .zero }
            var minX = first.x; var maxX = first.x
            var minY = first.y; var maxY = first.y
            for p in points {
                minX = min(minX, p.x); maxX = max(maxX, p.x)
                minY = min(minY, p.y); maxY = max(maxY, p.y)
            }
            return CGRect(x: minX, y: minY, width: max(maxX - minX, 10), height: max(maxY - minY, 10))
        }
    }
    
    /// Moves the annotation by a delta offset (dx, dy).
    public mutating func translate(by delta: CGSize) {
        switch type {
        case .arrow(let start, let end):
            type = .arrow(
                start: CGPoint(x: start.x + delta.width, y: start.y + delta.height),
                end: CGPoint(x: end.x + delta.width, y: end.y + delta.height)
            )
        case .rectangle(let rect, let isFilled):
            type = .rectangle(
                rect: CGRect(x: rect.origin.x + delta.width, y: rect.origin.y + delta.height, width: rect.width, height: rect.height),
                isFilled: isFilled
            )
        case .ellipse(let rect, let isFilled):
            type = .ellipse(
                rect: CGRect(x: rect.origin.x + delta.width, y: rect.origin.y + delta.height, width: rect.width, height: rect.height),
                isFilled: isFilled
            )
        case .text(let rect, let text, let fontSize):
            type = .text(
                rect: CGRect(x: rect.origin.x + delta.width, y: rect.origin.y + delta.height, width: rect.width, height: rect.height),
                text: text,
                fontSize: fontSize
            )
        case .highlighter(let points):
            let newPoints = points.map { CGPoint(x: $0.x + delta.width, y: $0.y + delta.height) }
            type = .highlighter(points: newPoints)
        case .redaction(let rect):
            type = .redaction(
                rect: CGRect(x: rect.origin.x + delta.width, y: rect.origin.y + delta.height, width: rect.width, height: rect.height)
            )
        case .line(let start, let end):
            type = .line(
                start: CGPoint(x: start.x + delta.width, y: start.y + delta.height),
                end: CGPoint(x: end.x + delta.width, y: end.y + delta.height)
            )
        case .pen(let points):
            type = .pen(points: points.map { CGPoint(x: $0.x + delta.width, y: $0.y + delta.height) })
        case .step(let centre):
            type = .step(centre: CGPoint(x: centre.x + delta.width, y: centre.y + delta.height))
        case .blur(let rect):
            type = .blur(rect: rect.offsetBy(dx: delta.width, dy: delta.height))
        case .pixelate(let rect):
            type = .pixelate(rect: rect.offsetBy(dx: delta.width, dy: delta.height))
        }
    }
}

// MARK: - Text boxes

/// The parts of a text box's font that can be changed. Text was always bold up to build 7.
public struct TextFace: Equatable, Sendable {
    public var bold: Bool
    public var italic: Bool

    public init(bold: Bool = true, italic: Bool = false) {
        self.bold = bold
        self.italic = italic
    }
}

/// How a text box is laid out, shared by the canvas and the export so the two match.
public enum TextBoxLayout {
    public static let defaultFontSize: CGFloat = 24
    /// The sizes offered in the editor's text options.
    public static let fontSizes: [CGFloat] = [16, 24, 36, 48, 72]

    public static func font(size: CGFloat, face: TextFace = TextFace()) -> NSFont {
        let upright = NSFont.systemFont(ofSize: size, weight: face.bold ? .bold : .regular)
        guard face.italic else { return upright }
        let traits = upright.fontDescriptor.symbolicTraits.union(.italic)
        return NSFont(descriptor: upright.fontDescriptor.withSymbolicTraits(traits), size: size) ?? upright
    }

    /// Space between the text and the edge of its fill or border.
    public static func padding(fontSize: CGFloat, boxed: Bool) -> CGFloat {
        boxed ? (fontSize * 0.3).rounded() : 0
    }

    public static func borderWidth(fontSize: CGFloat) -> CGFloat {
        max(2, (fontSize / 12).rounded())
    }

    /// The box as drawn: the stored rectangle, made taller when the wrapped text needs it.
    public static func frame(
        rect: CGRect, text: String, fontSize: CGFloat, boxed: Bool, face: TextFace = TextFace()
    ) -> CGRect {
        let norm = DisplayGeometry.normalizeRect(rect)
        let pad = padding(fontSize: fontSize, boxed: boxed)
        let textHeight = textSize(text, fontSize: fontSize, width: max(norm.width - pad * 2, 1), face: face).height
        return CGRect(x: norm.minX, y: norm.minY, width: norm.width, height: max(norm.height, textHeight + pad * 2))
    }

    /// The stored box once typing ends: widened so the text fits on one line, never past
    /// `maxX` (the image's right edge). A box already wide enough keeps its width.
    public static func fittedRect(
        rect: CGRect, text: String, fontSize: CGFloat, boxed: Bool, maxX: CGFloat, face: TextFace = TextFace()
    ) -> CGRect {
        let norm = DisplayGeometry.normalizeRect(rect)
        let oneLine = oneLineWidth(text, fontSize: fontSize, boxed: boxed, face: face)
        let width = min(max(norm.width, oneLine), max(maxX - norm.minX, norm.width))
        return CGRect(x: norm.minX, y: norm.minY, width: width, height: norm.height)
    }

    /// The width a box needs for its text not to wrap, with one spare pixel so rounding never
    /// pushes the last word onto a second line.
    public static func oneLineWidth(_ text: String, fontSize: CGFloat, boxed: Bool, face: TextFace = TextFace()) -> CGFloat {
        let pad = padding(fontSize: fontSize, boxed: boxed)
        return textSize(text, fontSize: fontSize, width: .greatestFiniteMagnitude, face: face).width + pad * 2 + 1
    }

    /// Whether the text sits on one line in this box.
    public static func fitsOnOneLine(
        rect: CGRect, text: String, fontSize: CGFloat, boxed: Bool, face: TextFace = TextFace()
    ) -> Bool {
        let norm = DisplayGeometry.normalizeRect(rect)
        let pad = padding(fontSize: fontSize, boxed: boxed)
        return textSize(text, fontSize: fontSize, width: .greatestFiniteMagnitude, face: face).width + pad * 2 <= norm.width
    }

    /// The rectangle the text itself is drawn in, inside the box's padding.
    public static func textRect(in frame: CGRect, fontSize: CGFloat, boxed: Bool) -> CGRect {
        let pad = padding(fontSize: fontSize, boxed: boxed)
        return frame.insetBy(dx: pad, dy: pad)
    }

    public static func attributes(
        fontSize: CGFloat, color: NSColor, face: TextFace = TextFace()
    ) -> [NSAttributedString.Key: Any] {
        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = .left
        paragraph.lineBreakMode = .byWordWrapping
        return [.font: font(size: fontSize, face: face), .foregroundColor: color, .paragraphStyle: paragraph]
    }

    static func textSize(_ text: String, fontSize: CGFloat, width: CGFloat, face: TextFace = TextFace()) -> CGSize {
        let measured = ((text.isEmpty ? " " : text) as NSString).boundingRect(
            with: CGSize(width: width, height: .greatestFiniteMagnitude),
            options: [.usesLineFragmentOrigin, .usesFontLeading],
            attributes: attributes(fontSize: fontSize, color: .black, face: face)
        )
        return CGSize(width: ceil(measured.width), height: ceil(measured.height))
    }
}

// MARK: - Editing with the select tool

/// A grab point on the selected mark: four corners for a box, the two ends of an arrow or a
/// line, and the handle that turns a box or text.
public enum AnnotationHandle: Equatable, Sendable, CaseIterable {
    case topLeft, topRight, bottomLeft, bottomRight
    case arrowStart, arrowEnd
    case turn

    public var isArrowEnd: Bool { self == .arrowStart || self == .arrowEnd }
}

extension AnnotationItem {
    /// The smallest box a resize leaves, in image pixels.
    public static let minimumEditSize: CGFloat = 4

    /// The frame the corner handles sit on, before the mark is turned, or nil for an arrow or a
    /// line (they have end handles).
    public var editFrame: CGRect? {
        switch type {
        case .arrow, .line:
            return nil
        case .rectangle(let rect, _), .ellipse(let rect, _), .redaction(let rect), .blur(let rect), .pixelate(let rect):
            return DisplayGeometry.normalizeRect(rect)
        case .text, .step:
            return boundingBox
        case .highlighter(let points), .pen(let points):
            return Self.extent(of: points)
        }
    }

    /// Where each handle sits, in image pixels.
    public var handlePositions: [(handle: AnnotationHandle, point: CGPoint)] { handlePositions(unit: 1) }

    /// `unit` is how many image pixels one screen point covers, so the turning handle stands the
    /// same distance off the mark at any zoom.
    public func handlePositions(unit: CGFloat) -> [(handle: AnnotationHandle, point: CGPoint)] {
        switch type {
        case .arrow(let start, let end), .line(let start, let end):
            return [(.arrowStart, start), (.arrowEnd, end)]
        case .step:
            return []
        default:
            break
        }
        let all = corners
        var handles: [(handle: AnnotationHandle, point: CGPoint)] = [
            (.topLeft, all[0]), (.topRight, all[1]), (.bottomLeft, all[3]), (.bottomRight, all[2]),
        ]
        if canTurn { handles.append((.turn, turnHandle(unit: unit))) }
        return handles
    }

    /// The handle under a point, if any. `tolerance` is the grab distance in image pixels.
    public func handle(at point: CGPoint, tolerance: CGFloat, unit: CGFloat = 1) -> AnnotationHandle? {
        handlePositions(unit: unit)
            .map { ($0.handle, hypot($0.point.x - point.x, $0.point.y - point.y)) }
            .filter { $0.1 <= tolerance }
            .min { $0.1 < $1.1 }?.0
    }

    /// Whether a point is on the mark. Arrows, lines and strokes are hit along their line, never
    /// in the empty rectangle round it; everything else within its bounds, as it is turned.
    public func contains(_ point: CGPoint, tolerance: CGFloat) -> Bool {
        switch type {
        case .arrow(let start, let end), .line(let start, let end):
            return Self.distance(from: point, toSegment: start, end) <= strokeWidth / 2 + tolerance
        case .pen(let points):
            return Self.isNear(point, points, within: strokeWidth / 2 + tolerance)
        case .highlighter(let points):
            return Self.isNear(point, points, within: strokeWidth * 1.25 + tolerance)
        case .step(let centre):
            return hypot(point.x - centre.x, point.y - centre.y) <= stepRadius + tolerance
        case .rectangle, .ellipse, .redaction, .blur, .pixelate, .text:
            return boundingBox.insetBy(dx: -tolerance, dy: -tolerance).contains(unturned(point))
        }
    }

    private static func isNear(_ point: CGPoint, _ points: [CGPoint], within reach: CGFloat) -> Bool {
        points.indices.contains { index in
            distance(from: point, toSegment: points[max(0, index - 1)], points[index]) <= reach
        }
    }

    /// This mark with a handle pressed at `press` and dragged to `point`. The handle moves by
    /// the pointer's movement, keeping its offset from the pointer, so a press that does not
    /// move changes nothing.
    public func resized(_ handle: AnnotationHandle, draggedFrom press: CGPoint, to point: CGPoint) -> AnnotationItem {
        guard press != point,
              let start = handlePositions.first(where: { $0.handle == handle })?.point else { return self }
        return resized(handle, to: CGPoint(x: start.x + point.x - press.x, y: start.y + point.y - press.y))
    }

    /// This mark with one handle dragged to `point`. Corners resize against the opposite
    /// corner, which stays where it is on screen however the mark is turned; an arrow's end
    /// handles repoint that end. Always computed from the mark as it was when the drag began, so
    /// the result never drifts.
    public func resized(_ handle: AnnotationHandle, to point: CGPoint) -> AnnotationItem {
        var item = self
        if case .arrow(let start, let end) = type {
            switch handle {
            case .arrowStart: item.type = .arrow(start: point, end: end)
            case .arrowEnd: item.type = .arrow(start: start, end: point)
            default: break
            }
            return item
        }
        if case .line(let start, let end) = type {
            switch handle {
            case .arrowStart: item.type = .line(start: point, end: end)
            case .arrowEnd: item.type = .line(start: start, end: point)
            default: break
            }
            return item
        }
        if case .step = type { return item }
        guard !handle.isArrowEnd, handle != .turn, let frame = editFrame else { return item }

        let fixedCorner: Int
        switch handle {
        case .topLeft: fixedCorner = 2
        case .topRight: fixedCorner = 3
        case .bottomLeft: fixedCorner = 1
        default: fixedCorner = 0
        }
        // The new box lies between the fixed corner and the pointer. Turning both back about
        // their middle gives it upright.
        let fixed = corners[fixedCorner]
        let middle = CGPoint(x: (fixed.x + point.x) / 2, y: (fixed.y + point.y) / 2)
        let anchor = Self.turned(fixed, about: middle, by: -rotation)
        let moved = Self.turned(point, about: middle, by: -rotation)
        // Past the anchor the box flips; it never gets smaller than the minimum.
        let dx = moved.x - anchor.x
        let dy = moved.y - anchor.y
        let width = max(abs(dx), Self.minimumEditSize)
        let height = max(abs(dy), Self.minimumEditSize)
        let newFrame = CGRect(
            x: dx < 0 ? anchor.x - width : anchor.x,
            y: dy < 0 ? anchor.y - height : anchor.y,
            width: width,
            height: height
        )

        switch type {
        case .rectangle(_, let isFilled):
            item.type = .rectangle(rect: newFrame, isFilled: isFilled)
        case .ellipse(_, let isFilled):
            item.type = .ellipse(rect: newFrame, isFilled: isFilled)
        case .redaction:
            item.type = .redaction(rect: newFrame)
        case .text(_, let text, let fontSize):
            item.type = .text(rect: newFrame, text: text, fontSize: fontSize)
        case .blur:
            item.type = .blur(rect: newFrame)
        case .pixelate:
            item.type = .pixelate(rect: newFrame)
        case .highlighter(let points):
            item.type = .highlighter(points: Self.scaled(points, from: frame, to: newFrame))
        case .pen(let points):
            item.type = .pen(points: Self.scaled(points, from: frame, to: newFrame))
        case .arrow, .line, .step:
            break
        }
        if rotation != 0 {
            // Text can be taller than its box and small boxes stop at the minimum: both move the
            // centre the box turns about, so put the fixed corner back.
            let corner = dy < 0 ? (dx < 0 ? 2 : 3) : (dx < 0 ? 1 : 0)
            let now = item.corners[corner]
            item.translate(by: CGSize(width: fixed.x - now.x, height: fixed.y - now.y))
        }
        return item
    }

    private static func scaled(_ points: [CGPoint], from frame: CGRect, to newFrame: CGRect) -> [CGPoint] {
        let scaleX = frame.width > 0 ? newFrame.width / frame.width : 1
        let scaleY = frame.height > 0 ? newFrame.height / frame.height : 1
        return points.map {
            CGPoint(
                x: newFrame.minX + ($0.x - frame.minX) * scaleX,
                y: newFrame.minY + ($0.y - frame.minY) * scaleY
            )
        }
    }

    /// Whether picking a colour changes this mark. A redaction is always solid black, and blur
    /// and pixelate show what is under them.
    public var takesColour: Bool {
        switch type {
        case .redaction, .blur, .pixelate: return false
        default: return true
        }
    }

    static func extent(of points: [CGPoint]) -> CGRect {
        guard let first = points.first else { return .zero }
        var minX = first.x, maxX = first.x, minY = first.y, maxY = first.y
        for p in points {
            minX = min(minX, p.x); maxX = max(maxX, p.x)
            minY = min(minY, p.y); maxY = max(maxY, p.y)
        }
        return CGRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
    }

    static func distance(from p: CGPoint, toSegment a: CGPoint, _ b: CGPoint) -> CGFloat {
        let dx = b.x - a.x, dy = b.y - a.y
        let lengthSquared = dx * dx + dy * dy
        guard lengthSquared > 0 else { return hypot(p.x - a.x, p.y - a.y) }
        let t = max(0, min(1, ((p.x - a.x) * dx + (p.y - a.y) * dy) / lengthSquared))
        return hypot(p.x - (a.x + t * dx), p.y - (a.y + t * dy))
    }
}

/// What the select tool's pointer is over: nothing, a mark's body, or a handle of the
/// selected mark. Decides both the drag (move or resize) and the cursor.
public enum CanvasPointerTarget: Equatable, Sendable {
    case none
    case body(UUID)
    case handle(UUID, AnnotationHandle)

    /// Handles of the selected mark win, then the topmost mark under the point.
    public static func resolve(
        at point: CGPoint,
        annotations: [AnnotationItem],
        selectedID: UUID?,
        tolerance: CGFloat,
        unit: CGFloat = 1
    ) -> CanvasPointerTarget {
        if let selectedID, let selected = annotations.first(where: { $0.id == selectedID }),
           let handle = selected.handle(at: point, tolerance: tolerance, unit: unit) {
            return .handle(selectedID, handle)
        }
        if let hit = annotations.last(where: { $0.contains(point, tolerance: tolerance) }) {
            return .body(hit.id)
        }
        return .none
    }
}

/// What Captures keeps of a screenshot's editing (C4 plan, decision 1): its marks and crop.
/// The output size is not kept: every capture starts at its native size.
public struct CaptureEditorState: Codable, Equatable, Sendable {
    public var annotations: [AnnotationItem]
    public var cropRect: CGRect?

    public init(annotations: [AnnotationItem] = [], cropRect: CGRect? = nil) {
        self.annotations = annotations
        self.cropRect = cropRect
    }

    public func encoded() -> Data? { try? JSONEncoder().encode(self) }

    public static func decoded(_ data: Data?) -> CaptureEditorState? {
        data.flatMap { try? JSONDecoder().decode(CaptureEditorState.self, from: $0) }
    }
}
