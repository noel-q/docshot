import Testing
import CoreGraphics
@testable import DocShot

@Suite("Preview Thumbnail Tests")
struct PreviewThumbnailTests {

    @Test("The button row is exactly Copy, five icon buttons and six gaps: 340 points")
    func testButtonRowWidth() {
        #expect(PreviewThumbnailLayout.buttonRowWidth == CGFloat(96 + 5 * 44 + 6 * 4))
        #expect(PreviewThumbnailLayout.buttonRowWidth == CGFloat(340))
    }

    @Test("Buttons run left to right as Copy, Save, Edit, Float, Recapture, Close")
    func testButtonOrder() {
        #expect(PreviewThumbnailAction.displayOrder == [.copy, .save, .edit, .float, .recapture, .discard])
        #expect(Set(PreviewThumbnailAction.displayOrder) == Set(PreviewThumbnailAction.allCases))
    }

    // MARK: - Layout

    @Test("A wide Retina capture is scaled into the box, keeping its aspect ratio")
    func testWideImageFits() {
        let size = PreviewThumbnailLayout.imageSize(forPixelSize: CGSize(width: 2880, height: 1800), backingScale: 2)
        #expect(size.width == 240)
        #expect(size.height == 150)
    }

    @Test("A tall capture is limited by height")
    func testTallImageFits() {
        let size = PreviewThumbnailLayout.imageSize(forPixelSize: CGSize(width: 600, height: 1800), backingScale: 2)
        #expect(size.height == 150)
        #expect(size.width == 50)
    }

    @Test("A small capture is never upscaled")
    func testSmallImageKeepsSize() {
        let size = PreviewThumbnailLayout.imageSize(forPixelSize: CGSize(width: 100, height: 60), backingScale: 2)
        #expect(size == CGSize(width: 50, height: 30))
    }

    @Test("A one-pixel capture still gets a visible size")
    func testTinyImage() {
        let size = PreviewThumbnailLayout.imageSize(forPixelSize: CGSize(width: 1, height: 1), backingScale: 2)
        #expect(size.width >= 1)
        #expect(size.height >= 1)
    }

    @Test("The panel sits in the bottom-right of the visible frame, inside it")
    func testPanelPlacement() {
        // A visible frame that starts above a bottom Dock and right of the display origin.
        let visible = CGRect(x: 1440, y: 80, width: 1920, height: 1000)
        let frame = PreviewThumbnailLayout.panelFrame(imageSize: CGSize(width: 240, height: 150), visibleFrame: visible)

        #expect(frame.maxX == visible.maxX - PreviewThumbnailLayout.screenMargin)
        #expect(frame.minY == visible.minY + PreviewThumbnailLayout.screenMargin)
        #expect(visible.contains(frame))
    }

    @Test("Cards stack upwards from the corner, newest lowest, then in a column to the left")
    func testStacking() {
        let visible = CGRect(x: 0, y: 0, width: 1440, height: 700)
        let size = CGSize(width: 300, height: 200)
        let frames = PreviewThumbnailLayout.stackedFrames(sizes: Array(repeating: size, count: 4), visibleFrame: visible)
        #expect(frames[3].origin == CGPoint(x: 1124, y: 16), "the newest is in the corner")
        #expect(frames[2].origin == CGPoint(x: 1124, y: 228))
        #expect(frames[1].origin == CGPoint(x: 1124, y: 440))
        #expect(frames[0].origin == CGPoint(x: 812, y: 16), "no room above: the next column")
        #expect(frames.allSatisfy { visible.contains($0) })
        #expect(PreviewThumbnailLayout.stackedFrames(sizes: [], visibleFrame: visible).isEmpty)
    }

    @Test("Cards never leave the screen, however many there are")
    func testStackingWhenFull() {
        let visible = CGRect(x: 0, y: 0, width: 700, height: 300)
        let size = CGSize(width: 300, height: 200)
        let frames = PreviewThumbnailLayout.stackedFrames(sizes: Array(repeating: size, count: 6), visibleFrame: visible)
        #expect(frames.allSatisfy { visible.contains($0) })
    }

    // MARK: - Leaving by itself

    @Test("A card leaves only once the screenshot is safe, and never while it is in use or set to stay")
    func testTimer() {
        var settings = CaptureSettings()
        #expect(PreviewCardTimer.delay(isSafe: true, isInUse: false, settings: settings) == 8)
        #expect(PreviewCardTimer.delay(isSafe: false, isInUse: false, settings: settings) == nil)
        #expect(PreviewCardTimer.delay(isSafe: true, isInUse: true, settings: settings) == nil)
        settings.cardSeconds = 20
        #expect(PreviewCardTimer.delay(isSafe: true, isInUse: false, settings: settings) == 20)
        settings.cardStays = true
        #expect(PreviewCardTimer.delay(isSafe: true, isInUse: false, settings: settings) == nil)
    }

    @Test("The panel is never narrower than the button row")
    func testPanelFitsButtons() {
        let frame = PreviewThumbnailLayout.panelFrame(
            imageSize: CGSize(width: 20, height: 150),
            visibleFrame: CGRect(x: 0, y: 0, width: 1440, height: 875)
        )
        #expect(frame.width >= PreviewThumbnailLayout.buttonRowWidth + PreviewThumbnailLayout.padding * 2)
    }
}
