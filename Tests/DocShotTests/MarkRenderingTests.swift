import AppKit
import CoreGraphics
import Testing
@testable import DocShot

/// Reads pixels back from an export, to prove each kind of mark reaches it.
@Suite("Mark rendering")
struct MarkRenderingTests {
    private typealias Pixel = (r: Int, g: Int, b: Int)

    /// Left half black, right half white.
    private func halves(width: Int = 200, height: Int = 200) -> CGImage {
        let context = CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )!
        context.setFillColor(CGColor(gray: 1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        context.setFillColor(CGColor(gray: 0, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width / 2, height: height))
        return context.makeImage()!
    }

    private func export(_ marks: [AnnotationItem], crop: CGRect? = nil) throws -> CGImage {
        let png = try #require(ImageRenderer.shared.renderFlattenedPNG(baseImage: halves(), annotations: marks, cropRect: crop))
        let source = try #require(CGImageSourceCreateWithData(png as CFData, nil))
        return try #require(CGImageSourceCreateImageAtIndex(source, 0, nil))
    }

    private func pixel(_ image: CGImage, _ x: Int, _ y: Int) throws -> Pixel {
        let sample = try #require(PixelSampler.sample(image: image, at: PixelCoordinate(x: x, y: y)))
        return (Int(sample.red), Int(sample.green), Int(sample.blue))
    }

    @Test("Lines, pen strokes and steps are drawn the right way up")
    func strokes() throws {
        let image = try export([
            AnnotationItem(type: .line(start: CGPoint(x: 110, y: 20), end: CGPoint(x: 190, y: 20)), color: .red, strokeWidth: 6),
            AnnotationItem(type: .pen(points: [CGPoint(x: 110, y: 60), CGPoint(x: 190, y: 60)]), color: .red, strokeWidth: 6),
            AnnotationItem(type: .step(centre: CGPoint(x: 150, y: 150)), color: .red, strokeWidth: 6),
        ])
        for (x, y) in [(150, 20), (150, 60), (133, 150)] {
            let p = try pixel(image, x, y)
            #expect(p.r > 180 && p.g < 100, "(\(x), \(y)): \(p)")
        }
        #expect(try pixel(image, 150, 100).g > 240)
    }

    @Test("Blur and pixelate mix what is under them and leave the rest sharp")
    func obscured() throws {
        for type in [AnnotationType.blur(rect: CGRect(x: 60, y: 50, width: 80, height: 60)),
                     .pixelate(rect: CGRect(x: 61, y: 50, width: 80, height: 60))] {
            var extras = MarkExtras()
            extras.strength = 10
            let image = try export([AnnotationItem(type: type, extras: extras)])
            let edge = try (96...104).map { try pixel(image, $0, 80).r }
            #expect(edge.contains { $0 > 40 && $0 < 215 }, "\(type) softened the edge: \(edge)")
            #expect(try pixel(image, 97, 150).r < 10, "outside is untouched")
            #expect(try pixel(image, 103, 150).r > 245, "outside is untouched")
        }
    }

    @Test("A redaction covers a blur, and the blur never carries what it hides")
    func redactionWins() throws {
        // The redaction hides all the white; blurring beside it must show none of it.
        let marks = [
            AnnotationItem(type: .redaction(rect: CGRect(x: 100, y: 0, width: 100, height: 200)), color: .black, strokeWidth: 0),
            AnnotationItem(type: .blur(rect: CGRect(x: 40, y: 40, width: 120, height: 100))),
        ]
        let image = try export(marks)
        for x in [60, 95, 99, 105, 150] {
            #expect(try pixel(image, x, 80).r < 8, "at \(x)")
        }
    }

    @Test("An outline with a fill shows both; opacity lets the picture through")
    func fills() throws {
        var style = MarkStyle()
        style.shape = .both
        style.extras.fill = .blue
        style.width = 6
        var box = AnnotationItem(
            type: .rectangle(rect: CGRect(x: 120, y: 40, width: 60, height: 60), isFilled: false),
            color: .red, strokeWidth: 6, extras: style.extras
        )
        let solid = try export([box])
        #expect(try pixel(solid, 120, 70).r > 180)
        let inside = try pixel(solid, 150, 70)
        #expect(inside.b > 180 && inside.r < 90)
        box.extras.fillOpacity = 0.5
        #expect(try pixel(try export([box]), 150, 70).r > 120)
    }

    @Test("A turned box is drawn where its corners are")
    func turned() throws {
        var bar = AnnotationItem(type: .rectangle(rect: CGRect(x: 110, y: 90, width: 80, height: 20), isFilled: true), color: .red)
        bar.rotation = .pi / 2
        let image = try export([bar])
        let along = try pixel(image, 150, 70)
        #expect(along.r > 180 && along.g < 100)
        #expect(try pixel(image, 120, 100).g > 240)
    }

    @Test("Dashes leave gaps, and a shadow darkens the picture beside the mark")
    func dashAndShadow() throws {
        var extras = MarkExtras()
        extras.dash = .dash
        let line = AnnotationItem(type: .line(start: CGPoint(x: 110, y: 50), end: CGPoint(x: 190, y: 50)), color: .red, strokeWidth: 4, extras: extras)
        let dashed = try export([line])
        #expect(try pixel(dashed, 114, 50).g < 120)
        #expect(try pixel(dashed, 126, 50).g > 200)

        extras.dash = .solid
        extras.shadow = true
        let box = AnnotationItem(type: .rectangle(rect: CGRect(x: 120, y: 80, width: 50, height: 50), isFilled: true), color: .red, extras: extras)
        let below = try pixel(try export([box]), 145, 135), above = try pixel(try export([box]), 145, 72)
        #expect(below.g < 240, "the shadow falls below the box: \(below)")
        #expect(below.g < above.g)
    }

    @Test("Steps left out by a crop still count")
    func croppedSteps() throws {
        // A lone step in the crop is the same picture as step 1 only if the first is ignored.
        let first = AnnotationItem(type: .step(centre: CGPoint(x: 20, y: 20)), strokeWidth: 8)
        let second = AnnotationItem(type: .step(centre: CGPoint(x: 150, y: 150)), strokeWidth: 8)
        let crop = CGRect(x: 100, y: 100, width: 100, height: 100)
        let both = try export([first, second], crop: crop), alone = try export([second], crop: crop)
        let differs = try (35..<65).contains { x in
            try (35..<65).contains { y in try pixel(both, x, y) != pixel(alone, x, y) }
        }
        #expect(differs)
    }
}
