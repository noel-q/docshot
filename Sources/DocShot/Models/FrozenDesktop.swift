import CoreGraphics
import Foundation

/// Every display as it was when the capture shortcut was pressed, laid out as one picture.
///
/// Its coordinates are pixels from the top left of the whole desktop, at the sharpest display's
/// scale, so a region or a mark can cross displays. Nothing here is written to disk: it lives
/// while the capture screen or a preview card that can recapture is open.
public struct FrozenDesktop: Sendable {
    public let displays: [DisplayDescriptor]
    /// The displays that could be frozen. One may be missing: see `SnapshotPlan`.
    public let snapshots: [DisplaySnapshot]
    /// The desktop's top left corner in global Core Graphics space.
    public let origin: CGPoint
    /// Pixels here per screen point.
    public let scale: CGFloat
    public let bounds: CGRect

    public init(displays: [DisplayDescriptor], snapshots: [DisplaySnapshot]) {
        let valid = displays.filter(\.isValid)
        let whole = valid.reduce(CGRect.null) { $0.union($1.frameInCG) }
        self.displays = valid
        self.snapshots = snapshots
        self.origin = whole.isNull ? .zero : whole.origin
        self.scale = valid.map(\.scale).max() ?? 1
        self.bounds = whole.isNull
            ? .zero
            : CGRect(x: 0, y: 0, width: whole.width * self.scale, height: whole.height * self.scale)
    }

    // MARK: Coordinates

    public func point(fromGlobal point: CGPoint) -> CGPoint {
        CGPoint(x: (point.x - origin.x) * scale, y: (point.y - origin.y) * scale)
    }

    public func globalPoint(from point: CGPoint) -> CGPoint {
        CGPoint(x: point.x / scale + origin.x, y: point.y / scale + origin.y)
    }

    public func rect(fromGlobal rect: CGRect) -> CGRect {
        CGRect(origin: point(fromGlobal: rect.origin), size: CGSize(width: rect.width * scale, height: rect.height * scale))
    }

    public func globalRect(from rect: CGRect) -> CGRect {
        CGRect(origin: globalPoint(from: rect.origin), size: CGSize(width: rect.width / scale, height: rect.height / scale))
    }

    /// The pictures where they lie, for blur and pixelate to read.
    public var picture: MarkPicture {
        MarkPicture(tiles: snapshots.map {
            MarkPicture.Tile(image: $0.image, frame: rect(fromGlobal: $0.descriptor.frameInCG))
        })
    }

    public func colour(at point: CGPoint) -> CodableColor? {
        let global = globalPoint(from: point)
        return snapshots.first { $0.contains(globalPoint: global) }?.sample(atGlobalPoint: global).map { CodableColor($0) }
    }

    // MARK: Cutting out a region

    public struct Cutout: @unchecked Sendable {
        public let image: CGImage
        /// Pixels in `image` per pixel here: under 1 for a region on a less sharp display.
        public let factor: CGFloat
    }

    /// The region's pixels, at the scale of the display it is on, or at the sharpest scale when
    /// it crosses displays. Nil when part of it was never frozen; it then has to be captured live.
    public func cutout(_ region: CGRect) -> Cutout? {
        // Sharing only an edge with a display is not being on it.
        let touched = displays.filter {
            let shared = rect(fromGlobal: $0.frameInCG).intersection(region)
            return !shared.isNull && shared.width > 0 && shared.height > 0
        }
        let parts = touched.compactMap { display in
            snapshots.first { $0.descriptor.displayID == display.displayID }
        }
        guard !parts.isEmpty, parts.count == touched.count else { return nil }

        if parts.count == 1 {
            let part = parts[0], frame = rect(fromGlobal: part.descriptor.frameInCG)
            // The picture's own size, not the display's: they should agree, but it is the picture
            // that is cut.
            let factor = CGFloat(part.image.width) / frame.width
            let area = CGRect(
                x: ((region.minX - frame.minX) * factor).rounded(), y: ((region.minY - frame.minY) * factor).rounded(),
                width: max((region.width * factor).rounded(), 1), height: max((region.height * factor).rounded(), 1)
            )
            return DisplayGeometry.cropImage(part.image, to: area).map { Cutout(image: $0, factor: factor) }
        }

        guard let context = CGContext(
            data: nil, width: Int(region.width), height: Int(region.height), bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }
        for part in parts {
            let frame = rect(fromGlobal: part.descriptor.frameInCG)
            // Bitmaps count up from the bottom.
            context.draw(part.image, in: CGRect(
                x: frame.minX - region.minX, y: region.maxY - frame.maxY, width: frame.width, height: frame.height
            ))
        }
        return context.makeImage().map { Cutout(image: $0, factor: 1) }
    }
}
