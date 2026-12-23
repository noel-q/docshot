import CoreGraphics
import Foundation

/// How a line is broken up.
public enum LineDash: String, Codable, CaseIterable, Sendable {
    case solid, dash, dot, dashDot

    /// The pattern for a line of this width; empty for solid. A dot is a zero-length dash with
    /// round ends.
    public func pattern(width: CGFloat) -> [CGFloat] {
        switch self {
        case .solid: return []
        case .dash: return [width * 3, width * 2]
        case .dot: return [0, width * 2]
        case .dashDot: return [width * 3, width * 1.5, width, width * 1.5]
        }
    }

    /// Dashes get flat ends, or the round ends would close the gaps between them.
    public var lineCap: CGLineCap { self == .dash || self == .dashDot ? .butt : .round }
}

/// How a rectangle or an ellipse is drawn: its line, filled in its own colour, or its line with
/// a second colour inside.
public enum ShapeFill: String, Codable, CaseIterable, Sendable {
    case outline, filled, both
}

public enum ArrowHeads: String, Codable, CaseIterable, Sendable {
    case end, both, open
}

public enum StepLabels: String, Codable, CaseIterable, Sendable {
    case numbers, letters

    /// The label for the nth step, counting from 1: the number, or A, B … Z, AA, AB.
    public func text(for number: Int) -> String {
        guard self == .letters else { return String(number) }
        var result = ""
        var left = number
        while left > 0 {
            result = String(UnicodeScalar(UInt8(65 + (left - 1) % 26))) + result
            left = (left - 1) / 26
        }
        return result
    }
}

/// The options a mark gained after build 7. They are kept together, and saved only when they
/// differ from the defaults, so marks from older builds open and look as they did.
public struct MarkExtras: Codable, Equatable, Sendable {
    public var dash: LineDash = .solid
    /// Rectangles and ellipses: `fill` inside the outline.
    public var hasFill = false
    public var fill: CodableColor = .white
    public var fillOpacity: Double = 1
    public var cornerRadius: CGFloat = 0
    public var shadow = false
    public var heads: ArrowHeads = .end
    public var bold = true
    public var italic = false
    /// The border round text; nil means the text's own colour.
    public var textBorderColour: CodableColor?
    public var stepLabels: StepLabels = .numbers
    /// How strongly blur and pixelate hide what is under them.
    public var strength: CGFloat = 6
    /// Not an option: under 1 when the mark was made smaller for a less sharp display. The fixed
    /// sizes, such as the smallest arrowhead, shrink with it.
    public var scale: CGFloat = 1

    public init() {}

    private enum CodingKeys: String, CodingKey {
        case dash, hasFill, fill, fillOpacity, cornerRadius, shadow, heads, bold, italic
        case textBorderColour, stepLabels, strength, scale
    }

    /// Anything missing or damaged takes its default, one option at a time.
    public init(from decoder: Decoder) throws {
        self.init()
        let container = try decoder.container(keyedBy: CodingKeys.self)
        func read<Value: Decodable>(_ key: CodingKeys, _ fallback: Value) -> Value {
            (try? container.decodeIfPresent(Value.self, forKey: key)) ?? fallback
        }
        dash = read(.dash, dash)
        hasFill = read(.hasFill, hasFill)
        fill = read(.fill, fill)
        fillOpacity = Double(MarkLimit.fillOpacity.clamped(CGFloat(read(.fillOpacity, fillOpacity))))
        cornerRadius = MarkLimit.cornerRadius.clamped(read(.cornerRadius, cornerRadius))
        shadow = read(.shadow, shadow)
        heads = read(.heads, heads)
        bold = read(.bold, bold)
        italic = read(.italic, italic)
        textBorderColour = (try? container.decodeIfPresent(CodableColor.self, forKey: .textBorderColour)) ?? nil
        stepLabels = read(.stepLabels, stepLabels)
        strength = min(max(read(.strength, strength), 0.5), 40)
        scale = min(max(read(.scale, scale), 0.1), 10)
    }
}

/// The options with a size, and how far each goes.
public enum MarkLimit: Sendable {
    case width, cornerRadius, textSize, strength, fillOpacity

    public var range: ClosedRange<CGFloat> {
        switch self {
        case .width: return 1...40
        case .cornerRadius: return 0...60
        case .textSize: return 10...120
        case .strength: return 2...20
        case .fillOpacity: return 0.1...1
        }
    }

    public func clamped(_ value: CGFloat) -> CGFloat {
        guard value.isFinite else { return range.lowerBound }
        return min(max(value, range.lowerBound), range.upperBound)
    }
}

/// Everything that can be set on a mark, in one place. The toolbar edits this; each mark uses
/// what applies to its kind. It is also what DocShot remembers for the next mark.
public struct MarkStyle: Codable, Equatable, Sendable {
    /// Line and border colour, text colour, and the disc of a step.
    public var colour: CodableColor = .red
    public var width: CGFloat = 4
    public var isFilled = false
    public var fontSize: CGFloat = TextBoxLayout.defaultFontSize
    public var textFill: CodableColor?
    public var textBorder = false
    public var extras = MarkExtras()

    public init() {}

    private enum CodingKeys: String, CodingKey {
        case colour, width, isFilled, fontSize, textFill, textBorder, extras
    }

    /// Anything missing or damaged takes its default, one option at a time.
    public init(from decoder: Decoder) throws {
        self.init()
        let container = try decoder.container(keyedBy: CodingKeys.self)
        func read<Value: Decodable>(_ key: CodingKeys, _ fallback: Value) -> Value {
            (try? container.decodeIfPresent(Value.self, forKey: key)) ?? fallback
        }
        colour = read(.colour, colour)
        width = MarkLimit.width.clamped(read(.width, width))
        isFilled = read(.isFilled, isFilled)
        fontSize = MarkLimit.textSize.clamped(read(.fontSize, fontSize))
        textFill = (try? container.decodeIfPresent(CodableColor.self, forKey: .textFill)) ?? nil
        textBorder = read(.textBorder, textBorder)
        extras = read(.extras, extras)
    }

    public var shape: ShapeFill {
        get { isFilled ? .filled : (extras.hasFill ? .both : .outline) }
        set {
            isFilled = newValue == .filled
            extras.hasFill = newValue == .both
        }
    }

    /// Nil when the text has no border.
    public var textBorderColour: CodableColor? {
        get { textBorder ? (extras.textBorderColour ?? colour) : nil }
        set {
            textBorder = newValue != nil
            extras.textBorderColour = newValue
        }
    }

    public subscript(limit: MarkLimit) -> CGFloat {
        get {
            switch limit {
            case .width: return width
            case .cornerRadius: return extras.cornerRadius
            case .textSize: return fontSize
            case .strength: return extras.strength
            case .fillOpacity: return CGFloat(extras.fillOpacity)
            }
        }
        set {
            let value = limit.clamped(newValue)
            switch limit {
            case .width: width = value
            case .cornerRadius: extras.cornerRadius = value
            case .textSize: fontSize = value
            case .strength: extras.strength = value
            case .fillOpacity: extras.fillOpacity = Double(value)
            }
        }
    }
}

/// One control in the options row.
public enum MarkOption: Equatable, Hashable, Sendable {
    case colour, shape, fill, width, dash, corner, shadow, heads
    case textSize, textStyle, textFill, textBorder, stepLabels, strength

    /// The options for each kind of mark, in the order they are shown.
    public static func options(for tool: AnnotationTool) -> [MarkOption] {
        switch tool {
        case .rectangle: return [.colour, .shape, .fill, .width, .dash, .corner, .shadow]
        case .ellipse: return [.colour, .shape, .fill, .width, .dash, .shadow]
        case .arrow: return [.colour, .width, .dash, .heads, .shadow]
        case .line, .pen: return [.colour, .width, .dash, .shadow]
        case .text: return [.colour, .textSize, .textStyle, .textFill, .textBorder, .shadow]
        case .step: return [.colour, .width, .stepLabels, .shadow]
        case .highlighter: return [.colour, .width]
        case .blur, .pixelate: return [.strength]
        case .redaction, .select, .crop, .eyedropper: return []
        }
    }

    /// Whether the option does anything yet. The row greys out the others where they are, so
    /// nothing in it ever moves.
    public func applies(to tool: AnnotationTool, style: MarkStyle) -> Bool {
        guard tool == .rectangle || tool == .ellipse else { return true }
        switch self {
        case .fill: return style.shape == .both
        case .width, .dash: return style.shape != .filled
        default: return true
        }
    }
}

extension AnnotationTool {
    /// The size that [ and ] change for this kind of mark.
    public var sizeLimit: MarkLimit? {
        switch self {
        case .text: return .textSize
        case .blur, .pixelate: return .strength
        case .redaction, .select, .crop, .eyedropper: return nil
        case .arrow, .line, .rectangle, .ellipse, .pen, .step, .highlighter: return .width
        }
    }
}

extension MarkStyle {
    /// The text sizes a word processor steps through, then tens.
    public static let textSizes: [CGFloat] = [
        10, 11, 12, 14, 16, 18, 20, 22, 24, 26, 28, 36, 48, 72, 80, 90, 100, 110, 120,
    ]

    public static func nextTextSize(after size: CGFloat, larger: Bool) -> CGFloat {
        (larger ? textSizes.first { $0 > size } : textSizes.last { $0 < size }) ?? size
    }

    /// One press of [ or ].
    public mutating func step(_ limit: MarkLimit, larger: Bool) {
        let by: CGFloat = limit == .textSize ? 2 : 1
        self[limit] += larger ? by : -by
    }
}

/// The colours a mark can have, so the picker and the eyedropper know which one they set.
public enum MarkColour: Equatable, Hashable, Sendable {
    case main, fill, textFill, textBorder

    /// The fill and the border of text can be left out.
    public var isOptional: Bool { self == .textFill || self == .textBorder }

    public func value(in style: MarkStyle) -> CodableColor? {
        switch self {
        case .main: return style.colour
        case .fill: return style.extras.fill
        case .textFill: return style.textFill
        case .textBorder: return style.textBorderColour
        }
    }

    /// None is ignored for a colour that can't be left out.
    public func set(_ colour: CodableColor?, in style: inout MarkStyle) {
        switch self {
        case .main: style.colour = colour ?? style.colour
        case .fill: style.extras.fill = colour ?? style.extras.fill
        case .textFill: style.textFill = colour
        case .textBorder: style.textBorderColour = colour
        }
    }

    /// Opacity goes with whichever colour does the filling.
    public func hasOpacity(for tool: AnnotationTool?, style: MarkStyle) -> Bool {
        guard let tool, MarkOption.options(for: tool).contains(.shape) else { return false }
        return self == .fill || (self == .main && style.shape == .filled)
    }
}
