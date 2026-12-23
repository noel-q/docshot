import Foundation
import CoreGraphics
import AppKit
import ImageIO
import SwiftUI

public final class ImageRenderer: @unchecked Sendable {
    public static let shared = ImageRenderer()
    
    private init() {}

    /// The crop actually applied by the render pipeline, in base-image pixel coordinates, or
    /// `nil` when the whole image is exported. Crops are normalised, clamped to the image,
    /// rejected below 10 px on either edge, then made integral so the resulting pixel
    /// dimensions are exactly predictable before rendering.
    public static func effectiveCropRect(baseWidth: Int, baseHeight: Int, cropRect: CGRect?) -> CGRect? {
        let fullImageBounds = CGRect(x: 0, y: 0, width: CGFloat(baseWidth), height: CGFloat(baseHeight))
        guard let crop = cropRect else { return nil }

        let clampedCrop = DisplayGeometry.normalizeRect(crop).intersection(fullImageBounds)
        guard !clampedCrop.isNull, clampedCrop.width >= 10, clampedCrop.height >= 10 else { return nil }

        let integralCrop = clampedCrop.integral.intersection(fullImageBounds)
        guard !integralCrop.isNull, integralCrop.width >= 1, integralCrop.height >= 1 else { return nil }

        return integralCrop
    }

    /// The pixel dimensions a flatten produces before any export resizing is applied.
    public static func flattenedPixelSize(baseWidth: Int, baseHeight: Int, cropRect: CGRect?) -> CGSize {
        if let crop = effectiveCropRect(baseWidth: baseWidth, baseHeight: baseHeight, cropRect: cropRect) {
            return CGSize(width: crop.width, height: crop.height)
        }
        return CGSize(width: CGFloat(baseWidth), height: CGFloat(baseHeight))
    }

    /// Flattens base image + redactions + annotations into PNG Data at native pixel resolution.
    /// When `outputSize` is supplied, the flattened result is resampled once, as the final step,
    /// to those exact pixel dimensions. Safe to call off the main thread.
    public func renderFlattenedPNG(
        baseImage: CGImage,
        annotations: [AnnotationItem],
        cropRect: CGRect? = nil,
        outputSize: CGSize? = nil
    ) -> Data? {
        var activeImage = baseImage
        var cropOffset = CGPoint.zero

        // 1. Clamp cropRect to base image bounds and translate coordinates
        if let clampedCrop = ImageRenderer.effectiveCropRect(
            baseWidth: baseImage.width,
            baseHeight: baseImage.height,
            cropRect: cropRect
        ) {
            if let cropped = DisplayGeometry.cropImage(baseImage, to: clampedCrop) {
                activeImage = cropped
                cropOffset = clampedCrop.origin
            }
        }
        
        // 2. Move the annotations into the crop's coordinates. Those outside it are clipped when
        // drawn, not dropped here: a step outside the crop still counts in the numbering.
        let shiftedAnnotations = annotations.map { item -> AnnotationItem in
            var shifted = item
            shifted.translate(by: CGSize(width: -cropOffset.x, height: -cropOffset.y))
            return shifted
        }
        
        let width = activeImage.width
        let height = activeImage.height
        let imageBounds = CGRect(x: 0, y: 0, width: CGFloat(width), height: CGFloat(height))
        
        // 3. Draw the picture and the marks over it with the editor canvas's own drawing. It
        // covers redactions with opaque black and keeps blur and pixelation from showing them.
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        guard let context = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: width * 4,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            return nil
        }
        
        context.clip(to: imageBounds)
        context.draw(activeImage, in: imageBounds)

        // The marks' coordinates run down from the top left; the bitmap's run up.
        context.saveGState()
        context.translateBy(x: 0, y: imageBounds.height)
        context.scaleBy(x: 1, y: -1)
        MarkRenderer.draw(shiftedAnnotations, in: context, picture: MarkPicture(activeImage))
        context.restoreGState()

        guard let flattenedImage = context.makeImage() else { return nil }

        // 4. Resize once, after flattening, so editing stays at native resolution
        let finalCGImage: CGImage
        if let outputSize {
            guard let resampled = resample(flattenedImage, to: outputSize) else { return nil }
            finalCGImage = resampled
        } else {
            finalCGImage = flattenedImage
        }

        // PNG encoding using CGImageDestination (thread-safe, does not require NSGraphicsContext)
        let mutableData = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(mutableData as CFMutableData, "public.png" as CFString, 1, nil) else {
            return nil
        }
        
        CGImageDestinationAddImage(destination, finalCGImage, nil)
        guard CGImageDestinationFinalize(destination) else {
            return nil
        }
        
        return mutableData as Data
    }
    
    /// Resamples a flattened image to exact pixel dimensions. Returns the input untouched when the
    /// dimensions already match, so a native-size export never pays for an extra copy.
    private func resample(_ image: CGImage, to size: CGSize) -> CGImage? {
        let width = Int(ExportSize.roundedPixels(Double(size.width)))
        let height = Int(ExportSize.roundedPixels(Double(size.height)))

        guard width != image.width || height != image.height else { return image }
        guard width <= ExportSize.maximumPixelCount / max(height, 1) else { return nil }

        let colorSpace = CGColorSpaceCreateDeviceRGB()
        guard let context = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: width * 4,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            return nil
        }

        context.interpolationQuality = .high
        context.draw(image, in: CGRect(x: 0, y: 0, width: CGFloat(width), height: CGFloat(height)))
        return context.makeImage()
    }

}
