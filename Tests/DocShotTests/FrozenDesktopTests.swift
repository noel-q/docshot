import CoreGraphics
import Testing
@testable import DocShot

@Suite("Frozen desktop")
struct FrozenDesktopTests {
    /// A plain picture of one colour, `width` by `height` pixels.
    private func picture(_ width: Int, _ height: Int, red: CGFloat) -> CGImage {
        let context = CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )!
        context.setFillColor(CGColor(srgbRed: red, green: 0, blue: 0, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        return context.makeImage()!
    }

    /// A sharp main display with a plain one to its left, 20 points lower.
    private let sharp = DisplayDescriptor(displayID: 1, frameInCG: CGRect(x: 0, y: 0, width: 100, height: 80), scale: 2)
    private let plain = DisplayDescriptor(displayID: 2, frameInCG: CGRect(x: -60, y: 20, width: 60, height: 40), scale: 1)

    private func desktop(missing: Set<CGDirectDisplayID> = []) -> FrozenDesktop {
        let all = [
            DisplaySnapshot(descriptor: sharp, image: picture(200, 160, red: 1)),
            DisplaySnapshot(descriptor: plain, image: picture(60, 40, red: 0)),
        ]
        return FrozenDesktop(displays: [sharp, plain], snapshots: all.filter { !missing.contains($0.descriptor.displayID) })
    }

    @Test("The desktop is one picture at the sharpest scale, from its own top left")
    func layout() {
        let whole = desktop()
        #expect(whole.scale == 2)
        #expect(whole.bounds == CGRect(x: 0, y: 0, width: 320, height: 160))
        #expect(whole.point(fromGlobal: CGPoint(x: -60, y: 20)) == CGPoint(x: 0, y: 40))
        let window = CGRect(x: 10, y: 10, width: 30, height: 20)
        #expect(whole.globalRect(from: whole.rect(fromGlobal: window)) == window)
    }

    @Test("A region on one display is cut at that display's own scale")
    func oneDisplay() throws {
        let onSharp = try #require(desktop().cutout(CGRect(x: 140, y: 20, width: 50, height: 30)))
        #expect(onSharp.image.width == 50 && onSharp.image.height == 30)
        #expect(onSharp.factor == 1)
        let onPlain = try #require(desktop().cutout(CGRect(x: 20, y: 60, width: 40, height: 20)))
        #expect(onPlain.image.width == 20 && onPlain.image.height == 10)
        #expect(onPlain.factor == 0.5)
    }

    @Test("A region across displays joins them")
    func across() throws {
        let cutout = try #require(desktop().cutout(CGRect(x: 100, y: 60, width: 40, height: 20)))
        #expect(cutout.image.width == 40 && cutout.factor == 1)
        let left = try #require(PixelSampler.sample(image: cutout.image, at: PixelCoordinate(x: 5, y: 10)))
        let right = try #require(PixelSampler.sample(image: cutout.image, at: PixelCoordinate(x: 35, y: 10)))
        #expect(left.red < 20)
        #expect(right.red > 200)
    }

    @Test("A display that was never frozen can't be cut, so it is captured live")
    func missingDisplay() {
        #expect(desktop(missing: [2]).cutout(CGRect(x: 20, y: 60, width: 40, height: 20)) == nil)
        #expect(desktop(missing: [2]).cutout(CGRect(x: 100, y: 60, width: 40, height: 20)) == nil)
        #expect(desktop(missing: [2]).cutout(CGRect(x: 140, y: 20, width: 50, height: 30)) != nil)
    }

    @Test("The eyedropper reads the frozen picture")
    func colour() {
        #expect(desktop().colour(at: CGPoint(x: 200, y: 50))?.hexString == "#FF0000")
        #expect(desktop().colour(at: CGPoint(x: 10, y: 50))?.hexString == "#000000")
        #expect(desktop().colour(at: CGPoint(x: 10, y: 5)) == nil)
    }
}
