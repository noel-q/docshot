import CoreGraphics
import Foundation
import Testing
@testable import DocShot

/// Close enough for angles worked out with sines and cosines.
private func near(_ a: CGPoint, _ b: CGPoint) -> Bool { hypot(a.x - b.x, a.y - b.y) < 0.01 }

@Suite("Mark geometry")
struct MarkGeometryTests {
    private func box(_ rect: CGRect, turned degrees: CGFloat = 0, shape: ShapeFill = .outline) -> AnnotationItem {
        var style = MarkStyle()
        style.shape = shape
        var item = AnnotationItem(type: .rectangle(rect: rect, isFilled: style.isFilled), strokeWidth: 4, extras: style.extras)
        item.rotation = degrees * .pi / 180
        return item
    }

    // MARK: Turning

    @Test("The handle turns a box, settling on a quarter turn when it is close")
    func turning() {
        let item = box(CGRect(x: 200, y: 200, width: 200, height: 100))
        let turned = item.turned(from: CGPoint(x: 300, y: 172), to: CGPoint(x: 500, y: 252), inSteps: false)
        #expect(near(turned.corners[0], CGPoint(x: 350, y: 150)))
        #expect(near(item.corners[0], CGPoint(x: 200, y: 200)))
    }

    @Test("Shift turns in steps of 15 degrees")
    func turningInSteps() {
        let item = box(CGRect(x: 200, y: 200, width: 200, height: 100))
        let turned = item.turned(from: CGPoint(x: 300, y: 172), to: CGPoint(x: 345, y: 180), inSteps: true)
        #expect((turned.rotation * 180 / .pi).rounded() == 30)
        #expect(item.turned(to: -0.001, inSteps: false).rotation == 0)
    }

    @Test("Resizing a turned box keeps the opposite corner still, even past it",
          arguments: [CGPoint(x: 500, y: 450), CGPoint(x: 120, y: 60)])
    func resizeTurned(to point: CGPoint) {
        let item = box(CGRect(x: 200, y: 200, width: 200, height: 100), turned: 25)
        let resized = item.resized(.bottomRight, to: point)
        #expect(resized.corners.contains { near($0, item.corners[0]) })
        #expect(resized.corners.contains { near($0, point) })
    }

    @Test("A box is picked up where it is seen once turned")
    func hitTurned() {
        let item = box(CGRect(x: 200, y: 200, width: 200, height: 100), turned: 90)
        #expect(!item.contains(CGPoint(x: 210, y: 210), tolerance: 8))
        #expect(item.contains(CGPoint(x: 300, y: 340), tolerance: 8))
    }

    @Test("The turning handle goes below a box at the top of the picture, and keeps its distance at any zoom")
    func turnHandlePlace() {
        let top = box(CGRect(x: 200, y: 5, width: 200, height: 100))
        #expect(top.handlePositions.last?.handle == .turn)
        #expect(top.handlePositions.last?.point == CGPoint(x: 300, y: 133))
        let lower = box(CGRect(x: 200, y: 200, width: 200, height: 100))
        #expect(lower.handlePositions(unit: 2).last?.point == CGPoint(x: 300, y: 144))
    }

    @Test("Only boxes and text turn, and steps have no handles")
    func whatTurns() {
        let line = AnnotationItem(type: .line(start: .zero, end: CGPoint(x: 9, y: 9)))
        #expect(line.handlePositions.map(\.handle) == [.arrowStart, .arrowEnd])
        #expect(line.turned(to: 1, inSteps: false) == line)
        #expect(AnnotationItem(type: .step(centre: .zero)).handlePositions.isEmpty)
        #expect(!AnnotationItem(type: .pen(points: [.zero])).handlePositions.contains { $0.handle == .turn })
    }

    @Test("Turned text keeps its corner when its size changes")
    func restyleTurnedText() {
        var item = AnnotationItem.text("Hello", in: CGRect(x: 500, y: 500, width: 10, height: 10), style: MarkStyle())
            .reworded("Hello", maxX: 4000)
        item.rotation = 0.6
        var style = item.style
        style.fontSize = 48
        let restyled = item.restyled(style, maxX: 4000)
        #expect(near(restyled.corners[0], item.corners[0]))
        #expect(restyled.boundingBox.width > item.boundingBox.width)
        style.fontSize = 24
        #expect(abs(restyled.restyled(style, maxX: 4000).boundingBox.width - item.boundingBox.width) <= 1,
                "a box that hugs its text shrinks with it")
    }

    // MARK: Holding the mark just drawn

    @Test("An outline is held by its edge only; a filled shape anywhere")
    func grip() {
        let rect = CGRect(x: 100, y: 100, width: 200, height: 200)
        let inside = CGPoint(x: 150, y: 150), edge = CGPoint(x: 100, y: 180)
        #expect(!box(rect).isGripped(at: inside, tolerance: 8))
        #expect(box(rect).isGripped(at: edge, tolerance: 8))
        #expect(box(rect, shape: .filled).isGripped(at: inside, tolerance: 8))
        #expect(box(rect, shape: .both).isGripped(at: inside, tolerance: 8))
        let oval = AnnotationItem(type: .ellipse(rect: rect, isFilled: false), strokeWidth: 4)
        #expect(!oval.isGripped(at: CGPoint(x: 200, y: 200), tolerance: 8))
        #expect(oval.isGripped(at: CGPoint(x: 100, y: 200), tolerance: 8))
    }

    @Test("Strokes are hit along their line, and never held while drawing more")
    func strokes() {
        let points = [CGPoint(x: 100, y: 100), CGPoint(x: 200, y: 200)]
        for type in [AnnotationType.pen(points: points), .highlighter(points: points)] {
            let item = AnnotationItem(type: type, strokeWidth: 4)
            #expect(item.contains(CGPoint(x: 150, y: 153), tolerance: 4))
            #expect(!item.contains(CGPoint(x: 190, y: 110), tolerance: 4))
            #expect(!item.isGripped(at: CGPoint(x: 150, y: 150), tolerance: 8))
            #expect(MarkDrag.begin(at: points[1], tool: item.tool, marks: [item], selectedID: item.id, unit: 1) == nil)
            #expect(MarkDrag.begin(at: points[1], tool: .select, marks: [item], selectedID: nil, unit: 1) != nil)
        }
    }

    // MARK: Drawing

    @Test("Shift draws squares and 45 degree lines")
    func constrained() {
        let start = CGPoint(x: 100, y: 100), end = CGPoint(x: 180, y: 90)
        let square = AnnotationItem.started(with: .rectangle, at: start, style: MarkStyle())?.drawn(from: start, to: end, constrained: true)
        #expect(square?.boundingBox == CGRect(x: 100, y: 20, width: 80, height: 80))
        let line = AnnotationItem.started(with: .line, at: start, style: MarkStyle())?.drawn(from: start, to: end, constrained: true)
        guard case .line(_, let tip)? = line?.type else { Issue.record("Expected a line"); return }
        #expect(abs(tip.y - 100) < 0.01)
    }

    @Test("Steps are numbered in the order they were placed")
    func numbering() {
        let steps = (0..<3).map { AnnotationItem.step(at: CGPoint(x: $0 * 100, y: 0), style: MarkStyle()) }
        let box = AnnotationItem(type: .redaction(rect: .zero))
        #expect([steps[0], box, steps[1], steps[2]].stepNumber(of: steps[2].id) == 3)
        #expect([steps[0], box, steps[2]].stepNumber(of: steps[2].id) == 2)
        #expect([box].stepNumber(of: box.id) == nil)
    }

    // MARK: Saving

    @Test("New marks and options survive a save; a plain mark saves as build 7 did")
    func saving() throws {
        var style = MarkStyle()
        style.extras.shadow = true
        style.extras.strength = 9
        var turned = AnnotationItem(type: .pixelate(rect: CGRect(x: 1, y: 2, width: 3, height: 4)), extras: style.extras)
        turned.rotation = 0.5
        let marks = [
            turned, AnnotationItem.step(at: CGPoint(x: 5, y: 5), style: style),
            AnnotationItem(type: .pen(points: [.zero, CGPoint(x: 4, y: 4)])),
            AnnotationItem(type: .line(start: .zero, end: CGPoint(x: 4, y: 4))),
        ]
        let data = try #require(CaptureEditorState(annotations: marks).encoded())
        #expect(CaptureEditorState.decoded(data)?.annotations == marks)

        let plain = AnnotationItem(type: .arrow(start: .zero, end: CGPoint(x: 4, y: 4)))
        let json = try #require(String(data: JSONEncoder().encode(plain), encoding: .utf8))
        #expect(!json.contains("extras"))
        #expect(!json.contains("rotation"))
    }

    @Test("A step made for a less sharp display shrinks as a whole")
    func scaledStep() {
        let step = AnnotationItem.step(at: CGPoint(x: 100, y: 100), style: MarkStyle())
        #expect(step.scaled(by: 0.5).stepRadius == step.stepRadius / 2)
        #expect(step.scaled(by: 0.5).boundingBox == CGRect(x: 40, y: 40, width: 20, height: 20))
    }

    @Test("A history keeps its shape in another picture's pixels")
    func movedHistory() {
        let box = AnnotationItem(type: .rectangle(rect: CGRect(x: 110, y: 120, width: 40, height: 20), isFilled: false), strokeWidth: 4)
        let moved = MarkHistory(marks: [box], undo: [[]], redo: [[box, box]])
            .moved(by: CGSize(width: -100, height: -100), scaledBy: 0.5)
        #expect(moved.marks[0].boundingBox == CGRect(x: 5, y: 10, width: 20, height: 10))
        #expect(moved.marks[0].strokeWidth == 2)
        #expect(moved.marks[0].id == box.id)
        #expect(moved.undo == [[]])
        #expect(moved.redo[0].count == 2)
    }
}
