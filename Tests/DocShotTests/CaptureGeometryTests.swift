import CoreGraphics
import Testing
@testable import DocShot

@Suite("Capture geometry")
struct CaptureGeometryTests {
    private let screen = CGSize(width: 1440, height: 900)
    private let bar = CGSize(width: 600, height: 80)

    @Test("The toolbar starts at the top centre and joins an open region")
    func toolbar() {
        func origin(_ region: CGRect?) -> CGPoint {
            CaptureGeometry.toolbarOrigin(size: bar, screen: screen, region: region)
        }
        #expect(origin(nil) == CGPoint(x: 420, y: 12))
        #expect(origin(CGRect(x: 500, y: 200, width: 400, height: 300)) == CGPoint(x: 400, y: 512), "below")
        #expect(origin(CGRect(x: 500, y: 300, width: 400, height: 560)) == CGPoint(x: 400, y: 208), "above")
        #expect(origin(CGRect(x: 0, y: 0, width: 1440, height: 900)) == CGPoint(x: 420, y: 808), "inside, at the bottom")
        #expect(origin(CGRect(x: 0, y: 200, width: 50, height: 50)).x == 8, "never off the side")
    }

    @Test("The magnifier changes sides near an edge and stays on the display")
    func magnifier() {
        let size = CGSize(width: 150, height: 150)
        func centre(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
            CaptureGeometry.besidePointer(CGPoint(x: x, y: y), size: size, screen: screen)
        }
        #expect(centre(700, 500) == CGPoint(x: 799, y: 401))
        #expect(centre(1430, 5) == CGPoint(x: 1331, y: 104))
    }

    @Test("Dragging a region handle past the far side flips the region")
    func resizing() {
        let rect = CGRect(x: 100, y: 100, width: 50, height: 40)
        #expect(CaptureGeometry.resized(rect, handle: .right, to: CGPoint(x: 60, y: 999)) == CGRect(x: 60, y: 100, width: 40, height: 40))
        #expect(CaptureGeometry.resized(rect, handle: .topLeft, to: CGPoint(x: 90, y: 90)) == CGRect(x: 90, y: 90, width: 60, height: 50))
        #expect(RegionHandle.bottom.point(on: rect) == CGPoint(x: 125, y: 140))
    }

    @Test("Moving stops at the edges, and nothing is left of a region outside them")
    func moving() {
        let bounds = CGRect(x: 0, y: 0, width: 200, height: 200)
        let rect = CGRect(x: 100, y: 100, width: 50, height: 40)
        #expect(CaptureGeometry.moved(rect, dx: 500, dy: -500, within: bounds) == CGRect(x: 150, y: 0, width: 50, height: 40))
        #expect(CaptureGeometry.clipped(CGRect(x: 10.4, y: 10.6, width: 5, height: 5), to: bounds) == CGRect(x: 10, y: 11, width: 5, height: 5))
        #expect(CaptureGeometry.clipped(CGRect(x: 300, y: 0, width: 5, height: 5), to: bounds) == nil)
    }
}
