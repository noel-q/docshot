import Testing
import CoreGraphics
import AppKit
@testable import DocShot

@Suite("DisplayGeometry Tests")
struct DisplayGeometryTests {
    
    @Test("Cocoa to CoreGraphics point conversion")
    func testPointConversion() {
        let mainHeight: CGFloat = 1080
        let cocoaPoint = CGPoint(x: 100, y: 800)
        let cgPoint = DisplayGeometry.cocoaToCGPoint(cocoaPoint, mainScreenHeight: mainHeight)
        
        #expect(cgPoint.x == 100)
        #expect(cgPoint.y == 280) // 1080 - 800
        
        let backToCocoa = DisplayGeometry.cgToCocoaPoint(cgPoint, mainScreenHeight: mainHeight)
        #expect(backToCocoa == cocoaPoint)
    }
    
    @Test("Cocoa to CoreGraphics rect conversion")
    func testRectConversion() {
        let mainHeight: CGFloat = 1080
        let cocoaRect = CGRect(x: 50, y: 600, width: 400, height: 300)
        let cgRect = DisplayGeometry.cocoaToCGRect(cocoaRect, mainScreenHeight: mainHeight)
        
        #expect(cgRect.origin.x == 50)
        #expect(cgRect.origin.y == 180)
        #expect(cgRect.width == 400)
        #expect(cgRect.height == 300)
        
        let backToCocoa = DisplayGeometry.cgToCocoaRect(cgRect, mainScreenHeight: mainHeight)
        #expect(backToCocoa == cocoaRect)
    }
    
    @Test("Multi-display with negative origin and mixed scale factors")
    func testMultiDisplayNegativeOrigin() {
        let mainHeight: CGFloat = 1080
        
        // Secondary screen positioned to the left of main screen (origin x: -1920, y: 0)
        let secondaryCocoaFrame = CGRect(x: -1920, y: 0, width: 1920, height: 1080)
        let secondaryCGRect = DisplayGeometry.cocoaToCGRect(secondaryCocoaFrame, mainScreenHeight: mainHeight)
        
        #expect(secondaryCGRect.origin.x == -1920)
        #expect(secondaryCGRect.origin.y == 0) // 1080 - (0 + 1080)
        #expect(secondaryCGRect.width == 1920)
        #expect(secondaryCGRect.height == 1080)
        
        // Test scale conversion across 1x and 2x Retina backing scale factors
        let rect1x = CGRect(x: 100, y: 100, width: 400, height: 300)
        let scaled1x = DisplayGeometry.scaleRect(rect1x, scale: 1.0)
        #expect(scaled1x == rect1x)
        
        let scaled2x = DisplayGeometry.scaleRect(rect1x, scale: 2.0)
        #expect(scaled2x == CGRect(x: 200, y: 200, width: 800, height: 600))
    }
    
    @Test("Rect normalization and scaling")
    func testRectNormalizeAndScale() {
        let invertedRect = CGRect(x: 200, y: 300, width: -100, height: -50)
        let normalized = DisplayGeometry.normalizeRect(invertedRect)
        
        #expect(normalized.origin.x == 100)
        #expect(normalized.origin.y == 250)
        #expect(normalized.width == 100)
        #expect(normalized.height == 50)
        
        let scaled = DisplayGeometry.scaleRect(normalized, scale: 2.0)
        #expect(scaled.origin.x == 200)
        #expect(scaled.origin.y == 500)
        #expect(scaled.width == 200)
        #expect(scaled.height == 100)
    }

    @Test("Overlay-local rectangles round-trip across a screen with an offset origin")
    func testOverlayLocalAndCocoaRectConversion() {
        // The screen is above and left of the main display. SwiftUI local coordinates start at
        // its visual top-left; AppKit screen coordinates start at the global bottom-left.
        let screenFrame = CGRect(x: -1440, y: 360, width: 1440, height: 900)
        let localRect = CGRect(x: 120, y: 80, width: 400, height: 300)

        let cocoaRect = DisplayGeometry.overlayLocalToCocoaRect(localRect, screenFrame: screenFrame)
        #expect(cocoaRect == CGRect(x: -1320, y: 880, width: 400, height: 300))
        #expect(DisplayGeometry.cocoaToOverlayLocalRect(cocoaRect, screenFrame: screenFrame) == localRect)
    }

    @Test("Overlay conversion maps the visual top edge to AppKit's maximum Y")
    func testOverlayTopEdgeConversion() {
        let screenFrame = CGRect(x: 0, y: 0, width: 1920, height: 1080)
        let localRect = CGRect(x: 50, y: 0, width: 100, height: 200)

        let cocoaRect = DisplayGeometry.overlayLocalToCocoaRect(localRect, screenFrame: screenFrame)
        #expect(cocoaRect == CGRect(x: 50, y: 880, width: 100, height: 200))
    }

    // Primary 1440 x 900 with the menu bar; a taller 2560 x 1440 display to its right, its top
    // 540 points above the primary's. In Cocoa space the second display's frame starts at y 0,
    // in Core Graphics space at y -540.
    private let primaryFrame = CGRect(x: 0, y: 0, width: 1440, height: 900)
    private let tallFrame = CGRect(x: 1440, y: 0, width: 2560, height: 1440)

    @Test("The flip height is the primary display's, whichever display is listed first")
    func testPrimaryScreenHeightIgnoresOrder() {
        #expect(DisplayGeometry.primaryScreenHeight(screenFrames: [primaryFrame, tallFrame]) == 900)
        #expect(DisplayGeometry.primaryScreenHeight(screenFrames: [tallFrame, primaryFrame]) == 900)
        #expect(DisplayGeometry.primaryScreenHeight(screenFrames: []) == nil)
    }

    @Test("A window on a taller second display is highlighted where it is")
    func testWindowHighlightOnTallerSecondDisplay() throws {
        let height = try #require(DisplayGeometry.primaryScreenHeight(screenFrames: [tallFrame, primaryFrame]))

        // The second display in CG space, and a window at its top-left corner.
        let tallInCG = DisplayGeometry.cocoaToCGRect(tallFrame, mainScreenHeight: height)
        #expect(tallInCG == CGRect(x: 1440, y: -540, width: 2560, height: 1440))
        let windowInCG = CGRect(x: 1440, y: -540, width: 800, height: 600)

        // The overlay on that display draws the window from its own top-left corner.
        let cocoa = DisplayGeometry.cgToCocoaRect(windowInCG, mainScreenHeight: height)
        let local = DisplayGeometry.cocoaToOverlayLocalRect(cocoa, screenFrame: tallFrame)
        #expect(local == CGRect(x: 0, y: 0, width: 800, height: 600))

        // Flipping against the taller display's height (what NSScreen.main gives when the key
        // window is on it) puts the same window 540 points too high, partly off the display.
        let wrongCocoa = DisplayGeometry.cgToCocoaRect(windowInCG, mainScreenHeight: tallFrame.height)
        let wrongLocal = DisplayGeometry.cocoaToOverlayLocalRect(wrongCocoa, screenFrame: tallFrame)
        #expect(wrongLocal.minY == -540)
    }

    @Test("A region dragged on the second display maps to the same CG rectangle as its window")
    func testRegionRoundTripOnTallerSecondDisplay() throws {
        let height = try #require(DisplayGeometry.primaryScreenHeight(screenFrames: [primaryFrame, tallFrame]))
        let local = CGRect(x: 100, y: 50, width: 300, height: 200)
        let cocoa = DisplayGeometry.overlayLocalToCocoaRect(local, screenFrame: tallFrame)
        let cg = DisplayGeometry.cocoaToCGRect(cocoa, mainScreenHeight: height)
        #expect(cg == CGRect(x: 1540, y: -490, width: 300, height: 200))
    }

    @Test("A display-change notification that changes no frame leaves the selector alone")
    func testDisplayLayoutChanged() {
        let frames = [primaryFrame, tallFrame]
        // Same frames, listed in another order: nothing to rebuild, so a drag survives.
        #expect(!DisplayGeometry.displayLayoutChanged(
            from: frames, primaryHeight: 900, to: [tallFrame, primaryFrame], primaryHeight: 900))
        // A display moved.
        let moved = CGRect(x: 1440, y: -200, width: 2560, height: 1440)
        #expect(DisplayGeometry.displayLayoutChanged(
            from: frames, primaryHeight: 900, to: [primaryFrame, moved], primaryHeight: 900))
        // A display was unplugged.
        #expect(DisplayGeometry.displayLayoutChanged(
            from: frames, primaryHeight: 900, to: [primaryFrame], primaryHeight: 900))
        // The primary height changed.
        #expect(DisplayGeometry.displayLayoutChanged(
            from: frames, primaryHeight: 900, to: frames, primaryHeight: 1440))
    }
}
