import Testing
import CoreGraphics
import AppKit
@testable import DocShot

@Suite("CropRendering Tests")
struct CropRenderingTests {
    
    private func createWhiteTestImage(width: Int = 200, height: Int = 200) -> CGImage {
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let context = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: width * 4,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )!
        context.setFillColor(CGColor(red: 1.0, green: 1.0, blue: 1.0, alpha: 1.0))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        return context.makeImage()!
    }
    
    private func getPixelColor(cgImage: CGImage, x: Int, y: Int) -> (r: UInt8, g: UInt8, b: UInt8, a: UInt8)? {
        let width = cgImage.width
        let height = cgImage.height
        guard x >= 0, x < width, y >= 0, y < height else { return nil }
        
        var pixel: [UInt8] = [0, 0, 0, 0]
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        guard let context = CGContext(
            data: &pixel,
            width: 1,
            height: 1,
            bitsPerComponent: 8,
            bytesPerRow: 4,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }
        
        // CGContext is Y-up: flip y coordinate
        context.draw(cgImage, in: CGRect(x: -CGFloat(x), y: -CGFloat(height - 1 - y), width: CGFloat(width), height: CGFloat(height)))
        return (pixel[0], pixel[1], pixel[2], pixel[3])
    }
    
    @Test("Crop rendering clamps crop rect, shifts annotations, and clips pixels deterministically")
    func testCropRenderingPixelShiftAndClipping() {
        let baseImage = createWhiteTestImage(width: 200, height: 200)
        
        // Solid red rectangle at un-cropped coordinates (40, 40) with size (80, 80)
        let redRectItem = AnnotationItem(
            type: .rectangle(rect: CGRect(x: 40, y: 40, width: 80, height: 80), isFilled: true),
            color: .red,
            strokeWidth: 0
        )
        
        // Crop region (50, 50, 100, 100)
        let cropRect = CGRect(x: 50, y: 50, width: 100, height: 100)
        
        guard let pngData = ImageRenderer.shared.renderFlattenedPNG(
            baseImage: baseImage,
            annotations: [redRectItem],
            cropRect: cropRect
        ) else {
            Issue.record("Failed to render cropped PNG")
            return
        }
        
        guard let nsImage = NSImage(data: pngData),
              let cgImage = nsImage.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
            Issue.record("Failed to create CGImage from exported PNG data")
            return
        }
        
        // Assert dimensions
        #expect(cgImage.width == 100)
        #expect(cgImage.height == 100)
        
        // Pixel at (10, 10) in cropped space corresponds to (60, 60) in original image.
        // It is inside the shifted red rectangle bounds (-10, -10) to (70, 70).
        if let pixelInside = getPixelColor(cgImage: cgImage, x: 10, y: 10) {
            #expect(pixelInside.r > 200, "Expected red channel > 200 inside shifted annotation, got \(pixelInside.r)")
            #expect(pixelInside.g <= 60, "Expected green channel <= 60 inside shifted annotation, got \(pixelInside.g)")
        } else {
            Issue.record("Failed to read pixel at (10, 10)")
        }
        
        // Pixel at (90, 90) in cropped space corresponds to (140, 140) in original image.
        // It is outside the shifted red rectangle bounds.
        if let pixelOutside = getPixelColor(cgImage: cgImage, x: 90, y: 90) {
            #expect(pixelOutside.r > 200, "Expected white background red channel > 200 outside annotation, got \(pixelOutside.r)")
            #expect(pixelOutside.g > 200, "Expected white background green channel > 200 outside annotation, got \(pixelOutside.g)")
            #expect(pixelOutside.b > 200, "Expected white background blue channel > 200 outside annotation, got \(pixelOutside.b)")
        } else {
            Issue.record("Failed to read pixel at (90, 90)")
        }
    }

    @Test("Redactions flatten to opaque black pixels")
    func testRedactionConcealsPixels() throws {
        let baseImage = createWhiteTestImage(width: 100, height: 100)
        let redaction = AnnotationItem(
            type: .redaction(rect: CGRect(x: 20, y: 20, width: 40, height: 40)),
            color: .black,
            strokeWidth: 0
        )

        guard let pngData = ImageRenderer.shared.renderFlattenedPNG(
            baseImage: baseImage,
            annotations: [redaction]
        ), let image = NSImage(data: pngData)?.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
            Issue.record("Failed to render redacted PNG")
            return
        }

        let concealed = try #require(getPixelColor(cgImage: image, x: 40, y: 40))
        #expect(concealed.r == 0)
        #expect(concealed.g == 0)
        #expect(concealed.b == 0)

        let uncovered = try #require(getPixelColor(cgImage: image, x: 80, y: 80))
        #expect(uncovered.r > 200)
        #expect(uncovered.g > 200)
        #expect(uncovered.b > 200)
    }

    @Test("A text box's fill, border and text all reach the exported image")
    func testTextFillBorderAndTextRender() throws {
        let base = createWhiteTestImage(width: 400, height: 200)
        let item = AnnotationItem(
            type: .text(rect: CGRect(x: 50, y: 40, width: 300, height: 100), text: "WWWW", fontSize: 48),
            color: .blue, textFill: .yellow, textBorder: true
        )
        let png = try #require(ImageRenderer.shared.renderFlattenedPNG(baseImage: base, annotations: [item]))
        let source = try #require(CGImageSourceCreateWithData(png as CFData, nil))
        let image = try #require(CGImageSourceCreateImageAtIndex(source, 0, nil))

        // Border, in the text colour, just inside the box's edge (top-left origin).
        let border = try #require(getPixelColor(cgImage: image, x: 51, y: 90))
        #expect(border.b > 180 && border.r < 120, "border at (51, 90): \(border)")
        // Fill inside the border, below the text.
        let fill = try #require(getPixelColor(cgImage: image, x: 300, y: 130))
        #expect(fill.r > 200 && fill.g > 160 && fill.b < 80, "fill at (300, 130): \(fill)")
        // Outside the box the picture is untouched.
        let outside = try #require(getPixelColor(cgImage: image, x: 20, y: 20))
        #expect(outside.r > 240 && outside.g > 240 && outside.b > 240)

        // Text: some blue pixels in the first line, inside the padding.
        let padding = Int(TextBoxLayout.padding(fontSize: 48, boxed: true))
        var bluePixels = 0
        for x in stride(from: 50 + padding, to: 300, by: 2) {
            for y in stride(from: 40 + padding, to: 40 + padding + 50, by: 2) {
                if let p = getPixelColor(cgImage: image, x: x, y: y), p.b > 150, p.r < 120, p.g < 160 { bluePixels += 1 }
            }
        }
        #expect(bluePixels > 50, "text drawn into the export: \(bluePixels) blue samples")
    }

    @Test("Plain text with no fill or border leaves the picture behind it")
    func testPlainTextHasNoBox() throws {
        let base = createWhiteTestImage(width: 400, height: 200)
        let item = AnnotationItem(type: .text(rect: CGRect(x: 50, y: 40, width: 300, height: 100), text: "Hi", fontSize: 24), color: .red)
        let png = try #require(ImageRenderer.shared.renderFlattenedPNG(baseImage: base, annotations: [item]))
        let source = try #require(CGImageSourceCreateWithData(png as CFData, nil))
        let image = try #require(CGImageSourceCreateImageAtIndex(source, 0, nil))
        let corner = try #require(getPixelColor(cgImage: image, x: 51, y: 41))
        #expect(corner.r > 240 && corner.g > 240 && corner.b > 240)
        let empty = try #require(getPixelColor(cgImage: image, x: 300, y: 130))
        #expect(empty.r > 240 && empty.g > 240 && empty.b > 240)
    }
}
