import CoreGraphics
import Foundation
import Testing
@testable import DocShot

// The rules of the capture screen, ported from DocShot for Windows (windows/tests/session.test.ts)
// so both platforms are held to the same behaviour. Where a key differs, the Mac's is used.

private let desktop = CGRect(x: 0, y: 0, width: 3840, height: 1080)
private let left = CGRect(x: 0, y: 0, width: 1920, height: 1080)
private let right = CGRect(x: 1920, y: 0, width: 1920, height: 1080)
private let front = CGRect(x: 100, y: 100, width: 800, height: 600)
private let back = CGRect(x: 50, y: 50, width: 1000, height: 900)

private func at(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x, y: y) }

private func start(
    keepsRegion: Bool = false, windows: [CGRect] = [front, back], previous: [AnnotationItem] = [], unit: CGFloat = 1
) -> CaptureSession {
    CaptureSession(
        setup: CaptureSession.Setup(desktop: desktop, displays: [left, right], windows: windows, unit: unit),
        pointer: at(3000, 500), keepsRegion: keepsRegion, previous: previous
    )
}

extension CaptureSession {
    fileprivate mutating func drag(_ a: CGPoint, _ b: CGPoint, _ modifiers: CaptureModifiers = []) {
        press(at: a, modifiers: modifiers)
        move(to: b, modifiers: modifiers)
        release(at: b, modifiers: modifiers)
    }

    fileprivate mutating func type(_ letter: String, _ modifiers: KeyChord.Modifiers = []) {
        key(KeyChord(letter, modifiers))
    }

    fileprivate var doneRegion: CGRect? {
        if case .done(_, let region, _) = outcome { return region }
        return nil
    }

    fileprivate var finishedAs: CaptureFinish? {
        if case .done(let how, _, _) = outcome { return how }
        return nil
    }
}

@Suite("Capture session: region")
struct CaptureSessionRegionTests {
    @Test("Letting go finishes the capture")
    func lettingGo() {
        var s = start()
        s.drag(at(300, 200), at(100, 50))
        #expect(s.outcome == .done(.shortcut, region: CGRect(x: 100, y: 50, width: 200, height: 150), window: nil))
    }

    @Test("A region can cross displays")
    func crossing() {
        var s = start()
        s.drag(at(1900, 10), at(1950, 60))
        #expect(s.doneRegion?.width == 50)
    }

    @Test("A click takes the front window, and says which")
    func clickWindow() {
        var s = start()
        s.move(to: at(200, 200))
        #expect(s.hover == front)
        s.drag(at(200, 200), at(202, 201))
        #expect(s.outcome == .done(.shortcut, region: front, window: 0))
    }

    @Test("A click on nothing keeps the capture going")
    func clickNothing() {
        var s = start()
        s.drag(at(3000, 500), at(3000, 500))
        #expect(s.outcome == nil)
        #expect(s.region == nil)
    }

    @Test("A window partly off the desktop is cut to it")
    func windowOffDesktop() {
        var s = start(windows: [CGRect(x: -50, y: -20, width: 200, height: 100)])
        s.drag(at(10, 10), at(10, 10))
        #expect(s.doneRegion == CGRect(x: 0, y: 0, width: 150, height: 80))
    }

    @Test("Shift makes a square, even at the edge")
    func square() {
        var s = start(keepsRegion: true)
        s.drag(at(100, 1000), at(400, 1040), .shift)
        #expect(s.region == CGRect(x: 100, y: 1000, width: 80, height: 80))
    }

    @Test("Space or Control carries the region while it is being drawn")
    func carrying() {
        var s = start(keepsRegion: true)
        s.press(at: at(100, 100))
        s.move(to: at(200, 200))
        s.move(to: at(250, 230), modifiers: .carry)
        #expect(s.region == CGRect(x: 150, y: 130, width: 100, height: 100))
        s.move(to: at(260, 240))
        s.release(at: at(260, 240))
        #expect(s.region == CGRect(x: 150, y: 130, width: 110, height: 110))
    }

    @Test("Option keeps the region open; then handles, moving, nudging and Return work")
    func openRegion() {
        var s = start()
        s.drag(at(100, 100), at(300, 300), .option)
        #expect(s.outcome == nil)
        #expect(s.hasOpenRegion)
        s.drag(at(300, 300), at(400, 350))
        #expect(s.region == CGRect(x: 100, y: 100, width: 300, height: 250))
        s.drag(at(200, 200), at(0, 0))
        #expect(s.region == CGRect(x: 0, y: 0, width: 300, height: 250))
        s.key(KeyChord("right", .shift))
        #expect(s.region?.minX == 10)
        s.key(KeyChord("return"))
        #expect(s.finishedAs == .shortcut)
    }

    @Test("A handle taken off centre does not jump")
    func handleOffCentre() {
        var s = start(keepsRegion: true)
        s.drag(at(100, 100), at(300, 300))
        s.drag(at(303, 298), at(303, 298))
        #expect(s.region == CGRect(x: 100, y: 100, width: 200, height: 200))
    }

    @Test("Space takes everything and ` takes the display under the pointer")
    func wholeScreens() {
        var all = start()
        all.key(KeyChord("space"))
        #expect(all.doneRegion == desktop)
        var one = start()
        one.type("`")
        #expect(one.doneRegion == right)
    }

    @Test("Command keys need a region, and say how to finish",
          arguments: [("c", CaptureFinish.copy), ("s", .save), ("f", .float), ("e", .edit)])
    func finishingKeys(letter: String, expected: CaptureFinish) {
        var s = start()
        let answer1 = s.key(KeyChord(letter, .command))
        #expect(!answer1)
        s.drag(at(0, 0), at(50, 50), .option)
        s.type(letter, .command)
        #expect(s.finishedAs == expected)
    }

    @Test("A window region that was adjusted is no longer just that window")
    func adjustedWindow() {
        var s = start(keepsRegion: true)
        s.drag(at(200, 200), at(200, 200))
        #expect(s.region == front)
        s.key(KeyChord("down"))
        s.key(KeyChord("return"))
        #expect(s.outcome == .done(.shortcut, region: front.offsetBy(dx: 0, dy: 1), window: nil))
    }

    @Test("On a display with two pixels to a point, small movements are twice as many pixels")
    func unit() {
        var s = start(unit: 2)
        s.drag(at(200, 200), at(208, 208))
        #expect(s.doneRegion == front, "8 pixels is 4 points: still a click")
    }

    @Test("Freezing the screen again keeps the marks and takes the new windows")
    func refreezing() {
        var s = start()
        s.type("l")
        s.drag(at(10, 10), at(90, 90))
        s.key(KeyChord("tab"))
        s.refreeze(CaptureSession.Setup(desktop: left, displays: [left], windows: [back], unit: 1))
        s.move(to: at(200, 200))
        #expect(s.hover == back)
        #expect(s.marks.count == 1)
    }
}

@Suite("Capture session: marks")
struct CaptureSessionMarkTests {
    @Test("Draw first, then select: the marks stay")
    func drawFirst() {
        var s = start()
        s.type("a")
        s.drag(at(10, 10), at(200, 100))
        #expect(s.outcome == nil)
        s.key(KeyChord("tab"))
        s.drag(at(0, 0), at(300, 300))
        #expect(s.finishedAs == .shortcut)
        #expect(s.marks.count == 1)
    }

    @Test("A stray click draws nothing and leaves nothing to undo")
    func strayClick() {
        var s = start()
        s.type("r")
        s.drag(at(10, 10), at(11, 11))
        #expect(s.marks.isEmpty)
        #expect(!s.canUndo)
    }

    @Test("Moving and repointing each undo in one step")
    func undoSteps() {
        var s = start()
        s.type("a")
        s.drag(at(100, 100), at(200, 100))
        s.type("v")
        s.drag(at(150, 100), at(150, 150))
        s.drag(at(200, 150), at(300, 300))
        #expect(s.marks[0].type == .arrow(start: at(100, 150), end: at(300, 300)))
        s.undo()
        #expect(s.marks[0].type == .arrow(start: at(100, 150), end: at(200, 150)))
        s.undo()
        #expect(s.marks[0].type == .arrow(start: at(100, 100), end: at(200, 100)))
        s.redo()
        #expect(s.marks[0].type == .arrow(start: at(100, 150), end: at(200, 150)))
    }

    @Test("Selecting without moving is not an edit")
    func selecting() {
        var s = start()
        s.type("r")
        s.drag(at(10, 10), at(90, 90))
        s.type("v")
        s.drag(at(50, 50), at(50, 50))
        s.undo()
        #expect(s.marks.isEmpty)
    }

    @Test("Right-click removes a step, and the others renumber")
    func steps() {
        var s = start()
        s.type("n")
        for x: CGFloat in [100, 200, 300] { s.drag(at(x, 100), at(x, 100)) }
        s.pressSecondary(at: at(200, 100))
        #expect(s.marks.map { s.marks.stepNumber(of: $0.id) } == [1, 2])
    }

    @Test("A new colour restyles the selected mark, and nothing once it is let go")
    func colours() {
        var s = start()
        s.type("r")
        s.drag(at(10, 10), at(90, 90))
        s.setStyle { $0.colour = .white }
        #expect(s.marks[0].color == .white)
        s.key(KeyChord("esc"))
        s.setStyle { $0.colour = .black }
        #expect(s.marks[0].color == .white)
        #expect(s.style.colour == .black)
    }

    @Test("Typing owns the keyboard, and empty text is dropped")
    func typing() {
        var s = start()
        s.type("t")
        s.press(at: at(50, 50))
        let answer2 = s.key(KeyChord("r"))
        #expect(!answer2)
        s.finishText("  ")
        #expect(s.marks.isEmpty)
        s.press(at: at(50, 50))
        s.finishText("Hi")
        #expect(s.marks.count == 1)
    }

    @Test("Text can be changed, and clearing it removes it")
    func editingText() {
        var s = start()
        s.type("t")
        s.press(at: at(50, 50))
        s.finishText("Hi")
        s.key(KeyChord("esc"))
        let answer3 = s.editText(at: at(55, 55))
        #expect(!answer3)
        s.type("v")
        let answer4 = s.editText(at: at(55, 55))
        #expect(answer4)
        s.finishText("Hello")
        guard case .text(_, "Hello", _) = s.marks[0].type else { Issue.record("Expected Hello"); return }
        s.editText(at: at(55, 55))
        s.finishText("")
        #expect(s.marks.isEmpty)
    }

    @Test("Typing that nothing holds can be let go of, and the text stays as it was")
    func abandonedTyping() {
        var s = start()
        s.type("t")
        s.press(at: at(50, 50))
        s.finishText("Hi")
        s.type("v")
        s.editText(at: at(55, 55))
        s.abandonTyping()
        #expect(s.typingAt == nil)
        guard case .text(_, "Hi", _) = s.marks[0].type else { Issue.record("Expected Hi"); return }
    }

    @Test("Text is measured again when its size changes")
    func textSize() {
        var s = start()
        s.type("t")
        s.press(at: at(50, 50))
        s.finishText("Hi")
        let before = s.marks[0].boundingBox
        s.setStyle { $0.fontSize = 50 }
        #expect(s.marks[0].boundingBox.width > before.width)
        #expect(s.marks[0].boundingBox.height > before.height)
        #expect(s.marks[0].boundingBox.origin == before.origin)
    }

    @Test("Cmd+Shift+> and < step through the text sizes, for text only")
    func textSizeSteps() {
        var s = start()
        s.type("r")
        let answer5 = s.key(KeyChord(".", [.command, .shift]))
        #expect(!answer5)
        s.type("t")
        s.press(at: at(50, 50))
        s.finishText("Hi")
        s.type(".", [.command, .shift])
        #expect(s.marks[0].style.fontSize == 26)
        s.type(".", [.command, .shift])
        #expect(s.marks[0].style.fontSize == 28)
        s.type(",", [.command, .shift])
        s.type(",", [.command, .shift])
        #expect(s.marks[0].style.fontSize == 24)
        for _ in 0..<40 { s.type(".", [.command, .shift]) }
        #expect(s.marks[0].style.fontSize == 120)
    }
}

@Suite("Capture session: leaving")
struct CaptureSessionLeavingTests {
    @Test("Escape goes back one step at a time")
    func escape() {
        var s = start(keepsRegion: true)
        s.drag(at(0, 0), at(300, 300))
        s.type("r")
        s.drag(at(10, 10), at(90, 90))
        s.type("v")
        s.drag(at(50, 50), at(50, 50))
        s.key(KeyChord("esc"))
        #expect(s.selectedID == nil)
        s.key(KeyChord("esc"))
        #expect(s.region == nil)
        s.key(KeyChord("esc"))
        #expect(s.outcome == .cancelled)
    }

    @Test("Escape during a drag drops only the drag")
    func escapeDrag() {
        var s = start()
        s.press(at: at(0, 0))
        s.move(to: at(100, 100))
        s.key(KeyChord("esc"))
        #expect(s.region == nil)
        #expect(s.outcome == nil)
        s.release(at: at(100, 100))
        #expect(s.outcome == nil)
    }

    @Test("Right-click on empty space cancels")
    func secondary() {
        var s = start()
        s.pressSecondary(at: at(3000, 500))
        #expect(s.outcome == .cancelled)
    }
}

@Suite("Capture session: options")
struct CaptureSessionStyleTests {
    @Test("One slider drag is one undo, and the next is another")
    func groups() {
        var s = start()
        s.type("r")
        s.drag(at(10, 10), at(90, 90))
        for width: CGFloat in [5, 6, 7] { s.setStyle(group: "first") { $0.width = width } }
        for width: CGFloat in [8, 9] { s.setStyle(group: "second") { $0.width = width } }
        s.undo()
        #expect(s.marks[0].strokeWidth == 7)
        s.undo()
        #expect(s.marks[0].strokeWidth == 4)
    }

    @Test("[ and ] change the size that fits the tool, within limits")
    func sizeKeys() {
        var s = start()
        let answer6 = s.key(KeyChord("]"))
        #expect(!answer6)
        s.type("a")
        s.type("]")
        #expect(s.style.width == 5)
        for _ in 0..<20 { s.type("[") }
        #expect(s.style.width == 1)
        s.type("b")
        s.type("]")
        #expect(s.style.extras.strength == MarkExtras().strength + 1)
    }

    @Test("The eyedropper keeps the selection and goes back to the tool before it")
    func eyedropper() {
        var s = start()
        s.type("r")
        s.drag(at(10, 10), at(90, 90))
        s.type("v")
        s.drag(at(50, 50), at(50, 50))
        s.type("i")
        s.type("i")
        #expect(s.selected?.tool == .rectangle)
        s.key(KeyChord("esc"))
        #expect(s.tool == .select)
        #expect(s.selected?.tool == .rectangle)

        s.setTool(.eyedropper, target: .fill)
        s.picked(.green)
        #expect(s.tool == .select)
        #expect(s.marks[0].extras.fill == .green)
        #expect(s.marks[0].color == .red)
    }
}

@Suite("Capture session: capture again")
struct CaptureSessionResumeTests {
    private func finished() -> CaptureSession {
        var s = start()
        s.type("a")
        s.drag(at(10, 10), at(200, 100))
        s.type("r")
        s.drag(at(300, 300), at(400, 400))
        s.key(KeyChord("tab"))
        s.drag(at(1000, 0), at(1200, 300))
        return s
    }

    @Test("Recapture keeps every mark, still editable and undoable")
    func recapture() {
        var s = start()
        s.resume(finished().history)
        #expect(s.region == nil)
        #expect(s.tool == .region)
        s.type("v")
        s.drag(at(350, 350), at(360, 350))
        #expect(s.marks[1].boundingBox.minX == 310)
        s.undo()
        s.undo()
        #expect(s.marks.count == 1)
        s.key(KeyChord("tab"))
        s.drag(at(0, 0), at(500, 500))
        #expect(s.finishedAs == .shortcut)
    }

    @Test("New marks never share an id with old ones")
    func ids() {
        var s = start()
        s.resume(finished().history)
        s.type("l")
        s.drag(at(600, 600), at(700, 700))
        #expect(Set(s.marks.map(\.id)).count == 3)
    }

    @Test("The finished capture is left alone, so cancelling loses nothing")
    func untouched() {
        let before = finished().history
        var s = start()
        s.resume(before)
        s.type("v")
        s.drag(at(350, 350), at(350, 350))
        s.key(KeyChord("delete"))
        #expect(s.marks.count == 1)
        #expect(before.marks.count == 2)
    }

    @Test("G brings the last drawings onto a new capture, once")
    func bringBack() {
        let old = finished().marks
        var s = start(previous: old)
        #expect(s.canBringBack)
        s.type("g")
        s.type("g")
        #expect(s.marks.count == 2)
        #expect(Set(s.marks.map(\.id)).isDisjoint(with: old.map(\.id)))
        s.undo()
        #expect(s.marks.isEmpty)
    }
}

@Suite("Capture session: the mark just drawn")
struct CaptureSessionLastMarkTests {
    @Test("It is selected, and the next one takes over")
    func selected() {
        var s = start()
        s.type("r")
        s.drag(at(100, 100), at(300, 300))
        #expect(s.selectedID == s.marks[0].id)
        s.drag(at(500, 500), at(600, 600))
        #expect(s.marks.count == 2)
        #expect(s.selectedID == s.marks[1].id)
        #expect(s.tool == .rectangle)
    }

    @Test("It is resized by its handle and moved by its edge")
    func adjusted() {
        var s = start()
        s.type("r")
        s.drag(at(100, 100), at(300, 300))
        s.drag(at(300, 300), at(400, 350))
        #expect(s.marks[0].boundingBox == CGRect(x: 100, y: 100, width: 300, height: 250))
        s.drag(at(100, 180), at(110, 180))
        #expect(s.marks[0].boundingBox == CGRect(x: 110, y: 100, width: 300, height: 250))
        #expect(s.marks.count == 1)
    }

    @Test("An outline leaves room to draw inside, but a filled one moves unless Command is held")
    func insideShapes() {
        var s = start()
        s.type("r")
        s.drag(at(100, 100), at(300, 300))
        s.drag(at(150, 150), at(200, 200))
        #expect(s.marks.count == 2)
        s.setStyle { $0.shape = .filled }
        s.drag(at(175, 175), at(185, 175))
        #expect(s.marks.count == 2)
        #expect(s.marks[1].boundingBox.minX == 160)
        s.drag(at(185, 175), at(230, 230), .command)
        #expect(s.marks.count == 3)
    }

    @Test("It does not catch the next pen stroke")
    func strokes() {
        var s = start()
        s.type("f")
        s.drag(at(100, 100), at(150, 150))
        s.drag(at(125, 125), at(180, 100))
        #expect(s.marks.count == 2)
    }

    @Test("A click elsewhere only lets go of it")
    func clickAway() {
        var s = start()
        s.type("r")
        s.drag(at(100, 100), at(300, 300))
        s.drag(at(600, 600), at(600, 600))
        #expect(s.selectedID == nil)
        #expect(s.marks.count == 1)
    }

    @Test("Its turning handle turns it, and undo turns it back in one step")
    func turning() {
        var s = start()
        s.type("r")
        s.drag(at(200, 200), at(400, 300))
        s.drag(at(300, 172), at(500, 252))
        let corner = s.marks[0].corners[0]
        #expect(hypot(corner.x - 350, corner.y - 150) < 0.01)
        s.undo()
        #expect(s.marks[0].corners[0] == at(200, 200))
    }
}

@Suite("Capture session: changed keys")
struct CaptureSessionKeyTests {
    @Test("Changed keys work, and the old ones stop")
    func changed() {
        var s = start()
        s.keys = Keymap.defaults.setting(.arrow, to: KeyChord("q")).setting(.undo, to: KeyChord("u", .command))
        let old = s.key(KeyChord("a"))
        #expect(!old)
        s.type("q")
        #expect(s.tool == .arrow)
        s.drag(at(10, 10), at(200, 100))
        let oldUndo = s.key(KeyChord("z", .command))
        #expect(!oldUndo)
        s.type("u", .command)
        #expect(s.marks.isEmpty)
    }

    @Test("Escape and the arrows stay the same whatever is changed, and Space carries during a drag")
    func fixed() {
        var s = start(keepsRegion: true)
        s.keys = Keymap.defaults.setting(.everything, to: nil)
        s.press(at: at(100, 100))
        s.move(to: at(200, 200))
        let carries = s.key(KeyChord("space"))
        #expect(carries)
        s.release(at: at(200, 200))
        s.key(KeyChord("right"))
        #expect(s.region?.minX == 101)
        s.key(KeyChord("esc"))
        #expect(s.region == nil)
        let idle = s.key(KeyChord("space"))
        #expect(!idle)
    }
}
