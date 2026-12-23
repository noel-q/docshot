import CoreGraphics

/// A grab point on an open region: its corners and the middle of each side.
public enum RegionHandle: CaseIterable, Equatable, Sendable {
    case top, topRight, right, bottomRight, bottom, bottomLeft, left, topLeft

    var isLeft: Bool { self == .left || self == .topLeft || self == .bottomLeft }
    var isRight: Bool { self == .right || self == .topRight || self == .bottomRight }
    var isTop: Bool { self == .top || self == .topLeft || self == .topRight }
    var isBottom: Bool { self == .bottom || self == .bottomLeft || self == .bottomRight }

    public func point(on rect: CGRect) -> CGPoint {
        CGPoint(
            x: isLeft ? rect.minX : (isRight ? rect.maxX : rect.midX),
            y: isTop ? rect.minY : (isBottom ? rect.maxY : rect.midY)
        )
    }
}

/// Region arithmetic for the capture screen, all with the origin at the top left.
public enum CaptureGeometry {
    public static func rect(from a: CGPoint, to b: CGPoint) -> CGRect {
        CGRect(x: min(a.x, b.x), y: min(a.y, b.y), width: abs(b.x - a.x), height: abs(b.y - a.y))
    }

    public static func distance(_ a: CGPoint, _ b: CGPoint) -> CGFloat { hypot(a.x - b.x, a.y - b.y) }

    /// The far corner that makes the shape from `a` to `b` a square, growing towards `b`.
    public static func squareCorner(from a: CGPoint, to b: CGPoint) -> CGPoint {
        let side = max(abs(b.x - a.x), abs(b.y - a.y))
        return CGPoint(x: a.x + (b.x < a.x ? -side : side), y: a.y + (b.y < a.y ? -side : side))
    }

    /// The square's far corner held inside `bounds`, so cutting it to the screen can't make it a
    /// rectangle.
    public static func squareCorner(from a: CGPoint, to b: CGPoint, inside bounds: CGRect) -> CGPoint {
        let corner = squareCorner(from: a, to: b)
        let roomX = corner.x < a.x ? a.x - bounds.minX : bounds.maxX - a.x
        let roomY = corner.y < a.y ? a.y - bounds.minY : bounds.maxY - a.y
        let side = min(abs(corner.x - a.x), roomX, roomY)
        return CGPoint(x: a.x + (corner.x < a.x ? -side : side), y: a.y + (corner.y < a.y ? -side : side))
    }

    /// `b` turned round `a` to the nearest 45 degrees.
    public static func snappedTo45(from a: CGPoint, to b: CGPoint) -> CGPoint {
        let step = CGFloat.pi / 4
        let angle = (atan2(b.y - a.y, b.x - a.x) / step).rounded() * step
        let length = distance(a, b)
        return CGPoint(x: a.x + length * cos(angle), y: a.y + length * sin(angle))
    }

    /// Whole pixels, cut to `bounds`. Nil when nothing is left.
    public static func clipped(_ rect: CGRect, to bounds: CGRect) -> CGRect? {
        let left = max(rect.minX.rounded(), bounds.minX), top = max(rect.minY.rounded(), bounds.minY)
        let right = min(rect.maxX.rounded(), bounds.maxX), bottom = min(rect.maxY.rounded(), bounds.maxY)
        guard right > left, bottom > top else { return nil }
        return CGRect(x: left, y: top, width: right - left, height: bottom - top)
    }

    /// Moves a rectangle without changing its size, stopping at the edges of `bounds`.
    public static func moved(_ rect: CGRect, dx: CGFloat, dy: CGFloat, within bounds: CGRect) -> CGRect {
        CGRect(
            x: max(bounds.minX, min(rect.minX + dx, bounds.maxX - rect.width)),
            y: max(bounds.minY, min(rect.minY + dy, bounds.maxY - rect.height)),
            width: rect.width, height: rect.height
        )
    }

    /// The rectangle with one handle dragged to `point`. Dragging past the far side flips it.
    public static func resized(_ rect: CGRect, handle: RegionHandle, to point: CGPoint) -> CGRect {
        var a = CGPoint(x: rect.minX, y: rect.minY), b = CGPoint(x: rect.maxX, y: rect.maxY)
        if handle.isLeft { a.x = point.x }
        if handle.isRight { b.x = point.x }
        if handle.isTop { a.y = point.y }
        if handle.isBottom { b.y = point.y }
        return self.rect(from: a, to: b)
    }
}

extension CaptureGeometry {
    /// Where the capture screen's toolbar goes on a display, in points from its top left: the
    /// top centre, or beside an open region so there is little to travel. Below the region if
    /// there is room, then above it, then over its lower edge.
    public static func toolbarOrigin(size: CGSize, screen: CGSize, region: CGRect?) -> CGPoint {
        let gap: CGFloat = 12, edge: CGFloat = 8
        var x = (screen.width - size.width) / 2, y = gap
        if let region {
            x = region.midX - size.width / 2
            let below = region.maxY + gap, above = region.minY - size.height - gap
            if below + size.height <= screen.height {
                y = below
            } else if above >= 0 {
                y = above
            } else {
                y = screen.height - size.height - gap
            }
        }
        return CGPoint(x: max(edge, min(x, screen.width - size.width - edge)).rounded(), y: max(edge, y).rounded())
    }

    /// Where something beside the pointer goes: up and to its right, or the other side near an
    /// edge of the display. Returns the centre.
    public static func besidePointer(_ pointer: CGPoint, size: CGSize, screen: CGSize) -> CGPoint {
        let offset: CGFloat = 24, halfWidth = size.width / 2, halfHeight = size.height / 2
        var x = pointer.x + offset + halfWidth
        if x + halfWidth > screen.width { x = pointer.x - offset - halfWidth }
        var y = pointer.y - offset - halfHeight
        if y - halfHeight < 0 { y = pointer.y + offset + halfHeight }
        return CGPoint(
            x: max(halfWidth, min(screen.width - halfWidth, x)), y: max(halfHeight, min(screen.height - halfHeight, y))
        )
    }
}
