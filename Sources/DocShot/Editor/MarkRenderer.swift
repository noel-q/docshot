import AppKit
import CoreGraphics
import CoreImage

/// The picture under the marks, for blur and pixelate to read. One image for a screenshot; one
/// for each display on the capture screen.
public struct MarkPicture: @unchecked Sendable {
    public struct Tile {
        public let image: CGImage
        /// Where the image sits, in the marks' own coordinates.
        public let frame: CGRect

        public init(image: CGImage, frame: CGRect) {
            self.image = image
            self.frame = frame
        }
    }

    public let tiles: [Tile]

    public init(tiles: [Tile]) {
        self.tiles = tiles
    }

    public init(_ image: CGImage) {
        self.init(tiles: [Tile(image: image, frame: CGRect(x: 0, y: 0, width: image.width, height: image.height))])
    }
}

/// Draws marks. The editor's canvas, the capture screen and the exported picture all use this,
/// so what is seen is what is copied or saved. (The video editor keeps its own drawing.)
///
/// The context's coordinates must run down from the top left, as the marks' do.
public enum MarkRenderer {
    /// Core Image contexts are thread-safe and costly to make.
    nonisolated(unsafe) private static let imageContext = CIContext()

    /// - Parameters:
    ///   - all: every mark on the picture, when `marks` is only some of them, so steps keep
    ///     their numbers.
    ///   - hiddenID: a text box being typed into; a text field stands in for it.
    public static func draw(
        _ marks: [AnnotationItem],
        among all: [AnnotationItem]? = nil,
        hiding hiddenID: UUID? = nil,
        in context: CGContext,
        picture: MarkPicture
    ) {
        let everything = all ?? marks
        let redactions = everything.filter { $0.tool == .redaction }
        let shown = marks.filter { $0.id != hiddenID }

        // Blur and pixelate change the picture itself, so they go under everything else, and a
        // redaction goes over them: nothing may show through or out of one.
        for mark in shown {
            switch mark.type {
            case .blur, .pixelate: drawObscured(mark, redactions: redactions, in: context, picture: picture)
            default: continue
            }
        }
        for mark in shown where mark.tool == .redaction {
            drawRedaction(mark, in: context)
        }
        for mark in shown {
            switch mark.type {
            case .blur, .pixelate, .redaction: continue
            default: drawVector(mark, number: everything.stepNumber(of: mark.id) ?? 1, in: context)
            }
        }
    }

    // MARK: Redaction, blur and pixelate

    /// Always opaque, and never softened at its edges.
    private static func drawRedaction(_ mark: AnnotationItem, in context: CGContext) {
        context.saveGState()
        context.setShouldAntialias(false)
        context.setFillColor(CGColor(gray: 0, alpha: 1))
        context.addPath(outline(of: mark.corners))
        context.fillPath()
        context.restoreGState()
    }

    private static func outline(of corners: [CGPoint]) -> CGPath {
        let path = CGMutablePath()
        path.addLines(between: corners)
        path.closeSubpath()
        return path
    }

    /// Only the shape turns. What shows through it stays lined up with the picture.
    private static func drawObscured(
        _ mark: AnnotationItem, redactions: [AnnotationItem], in context: CGContext, picture: MarkPicture
    ) {
        let area = mark.turnedExtent
        guard area.width >= 1, area.height >= 1 else { return }
        let patch: (image: CGImage, frame: CGRect)?
        if case .blur = mark.type {
            patch = blurred(area, strength: mark.extras.strength, redactions: redactions, picture: picture)
        } else {
            patch = pixelated(area, block: 2 * mark.extras.scale + mark.extras.strength * 2, redactions: redactions, picture: picture)
        }
        guard let patch else { return }

        context.saveGState()
        context.addPath(outline(of: mark.corners))
        context.clip()
        context.interpolationQuality = .none
        drawImage(patch.image, in: patch.frame, context: context)
        context.restoreGState()
    }

    private static func blurred(
        _ area: CGRect, strength: CGFloat, redactions: [AnnotationItem], picture: MarkPicture
    ) -> (image: CGImage, frame: CGRect)? {
        // Read from a little outside the box, or its edges would fade into the sharp picture.
        let radius = strength * 2
        guard let frame = whole(area.insetBy(dx: -radius * 3, dy: -radius * 3), in: picture),
              let sharp = redactedPicture(in: frame, redactions: redactions, picture: picture) else { return nil }
        let source = CIImage(cgImage: sharp)
        let soft = source.clampedToExtent().applyingGaussianBlur(sigma: Double(radius)).cropped(to: source.extent)
        guard let image = imageContext.createCGImage(soft, from: source.extent) else { return nil }
        return (image, frame)
    }

    private static func pixelated(
        _ area: CGRect, block: CGFloat, redactions: [AnnotationItem], picture: MarkPicture
    ) -> (image: CGImage, frame: CGRect)? {
        // Blocks are divided into the frame, never past the picture's edge: there they would be
        // part clear and let the sharp picture show through.
        guard let frame = whole(area, in: picture) else { return nil }
        let columns = max(1, Int((frame.width / block).rounded(.up)))
        let rows = max(1, Int((frame.height / block).rounded(.up)))
        guard let sharp = redactedPicture(in: frame, redactions: redactions, picture: picture),
              let context = bitmap(for: frame, width: columns, height: rows) else { return nil }
        context.interpolationQuality = .high
        drawImage(sharp, in: frame, context: context)
        guard let image = context.makeImage() else { return nil }
        return (image, frame)
    }

    /// `area` in whole pixels, no larger than the picture.
    private static func whole(_ area: CGRect, in picture: MarkPicture) -> CGRect? {
        let bounds = picture.tiles.reduce(CGRect.null) { $0.union($1.frame) }
        let frame = area.integral.intersection(bounds)
        guard !frame.isNull, frame.width >= 1, frame.height >= 1 else { return nil }
        return frame
    }

    /// Part of the picture at full size with every redaction already over it, so a blur beside
    /// one never spreads what it hides.
    private static func redactedPicture(
        in frame: CGRect, redactions: [AnnotationItem], picture: MarkPicture
    ) -> CGImage? {
        let width = Int(frame.width.rounded(.up)), height = Int(frame.height.rounded(.up))
        guard let context = bitmap(for: frame, width: width, height: height) else { return nil }
        for tile in picture.tiles where tile.frame.intersects(frame) {
            drawImage(tile.image, in: tile.frame, context: context)
        }
        for redaction in redactions { drawRedaction(redaction, in: context) }
        return context.makeImage()
    }

    // MARK: Bitmaps

    /// A clear bitmap whose coordinates are `frame`'s, running down from the top left.
    private static func bitmap(for frame: CGRect, width: Int, height: Int) -> CGContext? {
        guard width > 0, height > 0, frame.width > 0, frame.height > 0,
              let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(
                  data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                  space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
              ) else { return nil }
        context.translateBy(x: 0, y: CGFloat(height))
        context.scaleBy(x: CGFloat(width) / frame.width, y: -CGFloat(height) / frame.height)
        context.translateBy(x: -frame.minX, y: -frame.minY)
        return context
    }

    /// Images draw upwards; these coordinates run down.
    public static func drawImage(_ image: CGImage, in rect: CGRect, context: CGContext) {
        context.saveGState()
        context.translateBy(x: rect.minX, y: rect.maxY)
        context.scaleBy(x: 1, y: -1)
        context.draw(image, in: CGRect(origin: .zero, size: rect.size))
        context.restoreGState()
    }

    // MARK: Lines, shapes, text and steps

    private static func drawVector(_ mark: AnnotationItem, number: Int, in context: CGContext) {
        if case .highlighter = mark.type { return paint(mark, number: number, in: context) }
        guard mark.extras.shadow else { return paint(mark, number: number, in: context) }
        // Painted on its own first, so a border doesn't drop a shadow onto its own fill, and in
        // a bitmap because a shadow's offset ignores the coordinates of the context it is in.
        let frame = mark.paintedExtent.integral
        guard let layer = bitmap(for: frame, width: Int(frame.width), height: Int(frame.height)) else {
            return paint(mark, number: number, in: context)
        }
        let scale = mark.extras.scale
        layer.setShadow(offset: CGSize(width: 2 * scale, height: -3 * scale), blur: 8 * scale, color: CGColor(gray: 0, alpha: 0.55))
        layer.beginTransparencyLayer(auxiliaryInfo: nil)
        paint(mark, number: number, in: layer)
        layer.endTransparencyLayer()
        guard let image = layer.makeImage() else { return }
        drawImage(image, in: frame, context: context)
    }

    private static func paint(_ mark: AnnotationItem, number: Int, in context: CGContext) {
        context.saveGState()
        defer { context.restoreGState() }

        let colour = mark.color.nsColor.cgColor
        context.setStrokeColor(colour)
        context.setFillColor(colour)
        context.setLineWidth(mark.strokeWidth)
        context.setLineCap(.round)
        context.setLineJoin(.round)

        let box = mark.boundingBox
        if mark.rotation != 0 {
            context.translateBy(x: box.midX, y: box.midY)
            context.rotate(by: mark.rotation)
            context.translateBy(x: -box.midX, y: -box.midY)
        }

        switch mark.type {
        case .rectangle:
            let radius = min(mark.extras.cornerRadius, box.width / 2, box.height / 2)
            if radius <= 0 { context.setLineJoin(.miter) }
            let path = radius > 0
                ? CGPath(roundedRect: box, cornerWidth: radius, cornerHeight: radius, transform: nil)
                : CGPath(rect: box, transform: nil)
            paintShape(path, mark: mark, in: context)
        case .ellipse:
            paintShape(CGPath(ellipseIn: box, transform: nil), mark: mark, in: context)
        case .line(let start, let end):
            setDash(mark, in: context)
            context.move(to: start)
            context.addLine(to: end)
            context.strokePath()
        case .arrow(let start, let end):
            paintArrow(from: start, to: end, mark: mark, in: context)
        case .pen(let points):
            setDash(mark, in: context)
            stroke(points, in: context)
        case .highlighter(let points):
            context.setStrokeColor(mark.color.nsColor.withAlphaComponent(0.4).cgColor)
            context.setLineWidth(mark.strokeWidth * 2.5)
            stroke(points, in: context)
        case .text(_, let text, let fontSize):
            paintText(text, fontSize: fontSize, box: box, mark: mark, in: context)
        case .step(let centre):
            context.fillEllipse(in: box)
            paintLabel(mark.extras.stepLabels.text(for: number), at: centre, mark: mark, in: context)
        case .redaction, .blur, .pixelate:
            break
        }
    }

    private static func paintShape(_ path: CGPath, mark: AnnotationItem, in context: CGContext) {
        let shape = mark.style.shape
        if shape != .outline {
            let fill = shape == .both ? mark.extras.fill : mark.color
            context.saveGState()
            context.setAlpha(CGFloat(mark.extras.fillOpacity))
            context.setFillColor(fill.nsColor.cgColor)
            context.addPath(path)
            context.fillPath()
            context.restoreGState()
        }
        if shape != .filled {
            setDash(mark, in: context)
            context.addPath(path)
            context.strokePath()
        }
    }

    private static func setDash(_ mark: AnnotationItem, in context: CGContext) {
        let pattern = mark.extras.dash.pattern(width: mark.strokeWidth)
        // An all-zero pattern is not allowed, and a line with no width needs none.
        guard !pattern.isEmpty, mark.strokeWidth > 0 else { return }
        context.setLineCap(mark.extras.dash.lineCap)
        context.setLineDash(phase: 0, lengths: pattern)
    }

    private static func stroke(_ points: [CGPoint], in context: CGContext) {
        guard points.count > 1 else { return }
        context.addLines(between: points)
        context.strokePath()
    }

    private static func paintArrow(from start: CGPoint, to end: CGPoint, mark: AnnotationItem, in context: CGContext) {
        let angle = atan2(end.y - start.y, end.x - start.x)
        let length = hypot(end.x - start.x, end.y - start.y)
        let isDouble = mark.extras.heads == .both, isOpen = mark.extras.heads == .open
        let head = min(max(mark.strokeWidth * 4, 14 * mark.extras.scale), isDouble ? length / 2 : length)
        // The shaft stops inside a solid head, so its round end can't blunt the tip.
        let inset = isOpen ? 0 : head * 0.7
        let tail = isDouble ? inset : 0

        context.saveGState()
        setDash(mark, in: context)
        context.move(to: CGPoint(x: start.x + tail * cos(angle), y: start.y + tail * sin(angle)))
        context.addLine(to: CGPoint(x: end.x - inset * cos(angle), y: end.y - inset * sin(angle)))
        context.strokePath()
        context.restoreGState()

        func paintHead(at tip: CGPoint, pointing direction: CGFloat) {
            func wing(_ side: CGFloat) -> CGPoint {
                let spread = direction + side * .pi / 6
                return CGPoint(x: tip.x - head * cos(spread), y: tip.y - head * sin(spread))
            }
            context.move(to: wing(1))
            context.addLine(to: tip)
            context.addLine(to: wing(-1))
            if isOpen {
                context.strokePath()
            } else {
                context.closePath()
                context.fillPath()
            }
        }
        paintHead(at: end, pointing: angle)
        if isDouble { paintHead(at: start, pointing: angle + .pi) }
    }

    /// The fill, the border inside the box's edge, then the text inside its padding.
    private static func paintText(
        _ text: String, fontSize: CGFloat, box: CGRect, mark: AnnotationItem, in context: CGContext
    ) {
        if let fill = mark.textFill {
            context.setFillColor(fill.nsColor.cgColor)
            context.fill(box)
        }
        if let border = mark.style.textBorderColour {
            let width = TextBoxLayout.borderWidth(fontSize: fontSize)
            context.setStrokeColor(border.nsColor.cgColor)
            context.setLineWidth(width)
            context.setLineJoin(.miter)
            context.stroke(box.insetBy(dx: width / 2, dy: width / 2))
        }
        guard !text.isEmpty else { return }
        let attributes = TextBoxLayout.attributes(fontSize: fontSize, color: mark.color.nsColor, face: mark.textFace)
        withAppKit(context) {
            (text as NSString).draw(
                with: TextBoxLayout.textRect(in: box, fontSize: fontSize, boxed: mark.isBoxedText),
                options: [.usesLineFragmentOrigin, .usesFontLeading],
                attributes: attributes
            )
        }
    }

    private static func paintLabel(_ label: String, at centre: CGPoint, mark: AnnotationItem, in context: CGContext) {
        let size = mark.stepRadius * (label.count > 1 ? 0.95 : 1.15)
        let attributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: size, weight: .bold),
            .foregroundColor: mark.color.readableInk.nsColor,
        ]
        let measured = (label as NSString).size(withAttributes: attributes)
        withAppKit(context) {
            (label as NSString).draw(
                at: CGPoint(x: centre.x - measured.width / 2, y: centre.y - measured.height / 2),
                withAttributes: attributes
            )
        }
    }

    /// Text drawing goes through AppKit, so it needs this context made current; without it the
    /// text lands in whatever context happens to be current, or nowhere.
    private static func withAppKit(_ context: CGContext, _ draw: () -> Void) {
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: true)
        draw()
        NSGraphicsContext.restoreGraphicsState()
    }
}
