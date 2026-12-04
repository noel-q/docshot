import Testing
import CoreGraphics
import Foundation
@testable import DocShot

@Suite("AnnotationModel Tests")
struct AnnotationModelTests {
    
    @Test("Rectangle annotation bounding box and translation")
    func testRectangleAnnotation() {
        var item = AnnotationItem(
            type: .rectangle(rect: CGRect(x: 10, y: 20, width: 100, height: 50), isFilled: false),
            color: .red,
            strokeWidth: 2.0
        )
        
        #expect(item.boundingBox.origin.x == 10)
        #expect(item.boundingBox.origin.y == 20)
        #expect(item.boundingBox.width == 100)
        #expect(item.boundingBox.height == 50)
        
        item.translate(by: CGSize(width: 15, height: -5))
        
        #expect(item.boundingBox.origin.x == 25)
        #expect(item.boundingBox.origin.y == 15)
    }
    
    @Test("Arrow annotation bounding box and translation")
    func testArrowAnnotation() {
        var item = AnnotationItem(
            type: .arrow(start: CGPoint(x: 0, y: 0), end: CGPoint(x: 100, y: 50)),
            color: .blue,
            strokeWidth: 4.0
        )
        
        #expect(item.boundingBox.origin.x == 0)
        #expect(item.boundingBox.origin.y == 0)
        #expect(item.boundingBox.width == 100)
        #expect(item.boundingBox.height == 50)
        
        item.translate(by: CGSize(width: 20, height: 30))
        
        if case .arrow(let start, let end) = item.type {
            #expect(start == CGPoint(x: 20, y: 30))
            #expect(end == CGPoint(x: 120, y: 80))
        } else {
            Issue.record("Expected arrow type")
        }
    }

    // MARK: Build 6: resize, arrow ends, hit testing

    @Test("Corner handles resize boxes, ellipses and redactions against the opposite corner")
    func testCornerResize() {
        let rect = CGRect(x: 10, y: 20, width: 100, height: 50)
        for type in [AnnotationType.rectangle(rect: rect, isFilled: false), .ellipse(rect: rect, isFilled: true), .redaction(rect: rect)] {
            let item = AnnotationItem(type: type)
            #expect(item.resized(.bottomRight, to: CGPoint(x: 150, y: 100)).editFrame == CGRect(x: 10, y: 20, width: 140, height: 80))
            #expect(item.resized(.topLeft, to: CGPoint(x: 0, y: 0)).editFrame == CGRect(x: 0, y: 0, width: 110, height: 70))
            #expect(item.resized(.topRight, to: CGPoint(x: 60, y: 10)).editFrame == CGRect(x: 10, y: 10, width: 50, height: 60))
            #expect(item.resized(.bottomLeft, to: CGPoint(x: 30, y: 90)).editFrame == CGRect(x: 30, y: 20, width: 80, height: 70))
        }
        // The fill setting survives a resize.
        let filled = AnnotationItem(type: .rectangle(rect: rect, isFilled: true)).resized(.bottomRight, to: CGPoint(x: 50, y: 50))
        if case .rectangle(_, let isFilled) = filled.type { #expect(isFilled) } else { Issue.record("Expected rectangle") }
    }

    @Test("Dragging a corner past the opposite one flips the box, never below the minimum size")
    func testResizeFlipsAndClamps() {
        let item = AnnotationItem(type: .rectangle(rect: CGRect(x: 100, y: 100, width: 50, height: 50), isFilled: false))
        #expect(item.resized(.bottomRight, to: CGPoint(x: 80, y: 90)).editFrame == CGRect(x: 80, y: 90, width: 20, height: 10))
        let tiny = item.resized(.bottomRight, to: CGPoint(x: 100, y: 100)).editFrame
        #expect(tiny?.width == AnnotationItem.minimumEditSize)
        #expect(tiny?.height == AnnotationItem.minimumEditSize)
    }

    @Test("A highlight scales its stroke points into the new frame")
    func testHighlightResize() {
        let item = AnnotationItem(type: .highlighter(points: [CGPoint(x: 0, y: 0), CGPoint(x: 50, y: 10), CGPoint(x: 100, y: 20)]))
        #expect(item.editFrame == CGRect(x: 0, y: 0, width: 100, height: 20))
        let resized = item.resized(.bottomRight, to: CGPoint(x: 200, y: 40))
        guard case .highlighter(let points) = resized.type else { Issue.record("Expected highlight"); return }
        #expect(points == [CGPoint(x: 0, y: 0), CGPoint(x: 100, y: 20), CGPoint(x: 200, y: 40)])
    }

    @Test("A text box resizes its box and keeps its text, size and options")
    func testTextResize() {
        let item = AnnotationItem(
            type: .text(rect: CGRect(x: 10, y: 10, width: 200, height: 60), text: "Hi", fontSize: 24),
            color: .blue, textFill: .yellow, textBorder: true
        )
        let resized = item.resized(.bottomRight, to: CGPoint(x: 310, y: 110))
        guard case .text(let rect, let text, let fontSize) = resized.type else { Issue.record("Expected text"); return }
        #expect(rect == CGRect(x: 10, y: 10, width: 300, height: 100))
        #expect(text == "Hi")
        #expect(fontSize == 24)
        #expect(resized.textFill == .yellow)
        #expect(resized.textBorder)
    }

    @Test("Dragging either end of an arrow repoints only that end")
    func testArrowEnds() {
        let item = AnnotationItem(type: .arrow(start: CGPoint(x: 0, y: 0), end: CGPoint(x: 100, y: 100)))
        #expect(item.editFrame == nil)
        #expect(item.handlePositions.map(\.handle) == [.arrowStart, .arrowEnd])
        #expect(item.resized(.arrowStart, to: CGPoint(x: 30, y: 5)).type == .arrow(start: CGPoint(x: 30, y: 5), end: CGPoint(x: 100, y: 100)))
        #expect(item.resized(.arrowEnd, to: CGPoint(x: 200, y: 10)).type == .arrow(start: CGPoint(x: 0, y: 0), end: CGPoint(x: 200, y: 10)))
        // Corner handles mean nothing to an arrow.
        #expect(item.resized(.topLeft, to: CGPoint(x: 50, y: 50)) == item)
    }

    @Test("An arrow is hit along its line, not in the empty rectangle round it")
    func testArrowHitTest() {
        let item = AnnotationItem(type: .arrow(start: CGPoint(x: 0, y: 0), end: CGPoint(x: 100, y: 100)), strokeWidth: 4)
        #expect(item.contains(CGPoint(x: 50, y: 52), tolerance: 4))
        #expect(!item.contains(CGPoint(x: 90, y: 10), tolerance: 4))
        #expect(item.boundingBox.contains(CGPoint(x: 90, y: 10)), "the old rectangle would have hit here")
    }

    @Test("The selected mark's handles win over its body and over other marks")
    func testPointerTarget() {
        let box = AnnotationItem(type: .rectangle(rect: CGRect(x: 0, y: 0, width: 100, height: 100), isFilled: false))
        let arrow = AnnotationItem(type: .arrow(start: CGPoint(x: 100, y: 100), end: CGPoint(x: 200, y: 200)))
        let marks = [box, arrow]
        #expect(CanvasPointerTarget.resolve(at: CGPoint(x: 101, y: 99), annotations: marks, selectedID: box.id, tolerance: 6)
                == .handle(box.id, .bottomRight))
        #expect(CanvasPointerTarget.resolve(at: CGPoint(x: 101, y: 99), annotations: marks, selectedID: arrow.id, tolerance: 6)
                == .handle(arrow.id, .arrowStart))
        #expect(CanvasPointerTarget.resolve(at: CGPoint(x: 50, y: 50), annotations: marks, selectedID: arrow.id, tolerance: 6)
                == .body(box.id))
        #expect(CanvasPointerTarget.resolve(at: CGPoint(x: 190, y: 120), annotations: marks, selectedID: nil, tolerance: 6)
                == .none)
    }

    @Test("A redaction never takes a picked colour; everything else does")
    func testTakesColour() {
        #expect(!AnnotationItem(type: .redaction(rect: .zero)).takesColour)
        #expect(AnnotationItem(type: .arrow(start: .zero, end: CGPoint(x: 1, y: 1))).takesColour)
        #expect(AnnotationItem(type: .text(rect: .zero, text: "", fontSize: 24)).takesColour)
    }

    // MARK: Build 6: text options and saved captures

    /// Exactly what build 5's synthesised Codable wrote for an AnnotationItem.
    private struct Build5Item: Codable {
        let id: UUID
        let type: AnnotationType
        let color: CodableColor
        let strokeWidth: CGFloat
    }

    private struct Build5State: Codable {
        let annotations: [Build5Item]
        let cropRect: CGRect?
    }

    @Test("A capture saved by build 5 still opens, its text with no fill and no border")
    func testDecodesBuild5State() throws {
        let id = UUID()
        let old = Build5State(annotations: [
            Build5Item(id: id, type: .text(rect: CGRect(x: 1, y: 2, width: 300, height: 40), text: "Old note", fontSize: 24), color: .orange, strokeWidth: 3),
            Build5Item(id: UUID(), type: .arrow(start: .zero, end: CGPoint(x: 5, y: 5)), color: .red, strokeWidth: 4),
        ], cropRect: CGRect(x: 0, y: 0, width: 50, height: 50))
        let data = try JSONEncoder().encode(old)

        let state = try #require(CaptureEditorState.decoded(data))
        #expect(state.annotations.count == 2)
        #expect(state.cropRect == CGRect(x: 0, y: 0, width: 50, height: 50))
        let text = state.annotations[0]
        #expect(text.id == id)
        #expect(text.type == .text(rect: CGRect(x: 1, y: 2, width: 300, height: 40), text: "Old note", fontSize: 24))
        #expect(text.color == .orange)
        #expect(text.textFill == nil)
        #expect(!text.textBorder)
    }

    @Test("A literal build 5 saved state decodes")
    func testDecodesBuild5Literal() throws {
        let json = """
        {"annotations":[{"id":"6B1D3C5E-2F7A-4E31-9C2B-0D7E8F9A1B2C","type":{"text":{"rect":[[10,20],[300,40]],"text":"Hello","fontSize":24}},\
        "color":{"red":0.9,"green":0.2,"blue":0.2,"alpha":1},"strokeWidth":4}]}
        """
        let state = try #require(CaptureEditorState.decoded(Data(json.utf8)))
        #expect(state.cropRect == nil)
        #expect(state.annotations.first?.type == .text(rect: CGRect(x: 10, y: 20, width: 300, height: 40), text: "Hello", fontSize: 24))
        #expect(state.annotations.first?.textFill == nil)
        #expect(state.annotations.first?.textBorder == false)
    }

    @Test("Text options survive a save and reopen; marks without them save as before")
    func testTextOptionsRoundTrip() throws {
        let boxed = AnnotationItem(
            type: .text(rect: CGRect(x: 0, y: 0, width: 100, height: 40), text: "Hi", fontSize: 48),
            color: .white, textFill: .black, textBorder: true
        )
        let plain = AnnotationItem(type: .rectangle(rect: CGRect(x: 0, y: 0, width: 10, height: 10), isFilled: false))
        let data = try #require(CaptureEditorState(annotations: [boxed, plain]).encoded())
        let state = try #require(CaptureEditorState.decoded(data))
        #expect(state.annotations == [boxed, plain])

        let plainJSON = try #require(String(data: JSONEncoder().encode(plain), encoding: .utf8))
        #expect(!plainJSON.contains("textFill"))
        #expect(!plainJSON.contains("textBorder"))
    }

    @Test("A boxed text box pads its text and grows to fit it; a plain one keeps its box")
    func testTextBoxLayout() {
        let rect = CGRect(x: 0, y: 0, width: 200, height: 10)
        let plain = TextBoxLayout.frame(rect: rect, text: "One", fontSize: 24, boxed: false)
        #expect(plain.width == 200)
        #expect(plain.height > 24, "grown to fit one line of 24 pt text")
        let boxed = TextBoxLayout.frame(rect: rect, text: "One", fontSize: 24, boxed: true)
        #expect(boxed.height == plain.height + TextBoxLayout.padding(fontSize: 24, boxed: true) * 2)
        let wrapped = TextBoxLayout.frame(rect: rect, text: "One two three four five six seven", fontSize: 24, boxed: false)
        #expect(wrapped.height >= plain.height * 2, "long text wraps inside the box's width")
        let tall = TextBoxLayout.frame(rect: CGRect(x: 0, y: 0, width: 200, height: 300), text: "One", fontSize: 24, boxed: true)
        #expect(tall.height == 300, "a box taller than its text keeps its height")
    }

    @Test("When typing ends a narrow box widens to fit one line, up to the image's edge")
    func testFittedTextRect() {
        let narrow = CGRect(x: 100, y: 50, width: 120, height: 40)
        let fitted = TextBoxLayout.fittedRect(rect: narrow, text: "Ship it today", fontSize: 48, boxed: true, maxX: 2000)
        #expect(fitted.width > 120)
        #expect(fitted.origin == narrow.origin)
        #expect(fitted.height == 40)
        let laidOut = TextBoxLayout.frame(rect: fitted, text: "Ship it today", fontSize: 48, boxed: true)
        let oneLine = TextBoxLayout.frame(rect: fitted, text: "S", fontSize: 48, boxed: true)
        #expect(laidOut.height == oneLine.height, "the text now fits on one line")

        let capped = TextBoxLayout.fittedRect(rect: narrow, text: "Ship it today", fontSize: 48, boxed: true, maxX: 300)
        #expect(capped.maxX == 300)
        let wide = CGRect(x: 0, y: 0, width: 900, height: 40)
        #expect(TextBoxLayout.fittedRect(rect: wide, text: "Hi", fontSize: 24, boxed: false, maxX: 2000) == wide)
    }
}
