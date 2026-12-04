import Testing
import CoreGraphics
import AppKit
@testable import DocShot

@Suite("EditorViewModel Tests")
struct EditorViewModelTests {
    
    private func createBlankImage(width: Int = 200) -> CGImage {
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let context = CGContext(
            data: nil,
            width: width,
            height: 200,
            bitsPerComponent: 8,
            bytesPerRow: width * 4,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )!
        return context.makeImage()!
    }
    
    @Test("Adding annotation and undo/redo")
    @MainActor
    func testAddAnnotationUndoRedo() {
        let image = createBlankImage()
        let vm = EditorViewModel(baseImage: image)
        
        #expect(vm.annotations.isEmpty)
        #expect(!vm.canUndo)
        
        let item = AnnotationItem(
            type: .rectangle(rect: CGRect(x: 10, y: 10, width: 40, height: 40), isFilled: false),
            color: .green,
            strokeWidth: 2.0
        )
        
        vm.addAnnotation(item)
        
        #expect(vm.annotations.count == 1)
        #expect(vm.selectedAnnotationID == item.id)
        #expect(vm.canUndo)
        
        vm.undo()
        
        #expect(vm.annotations.isEmpty)
        #expect(vm.selectedAnnotationID == nil)
        #expect(vm.canRedo)
        
        vm.redo()
        
        #expect(vm.annotations.count == 1)
        #expect(vm.selectedAnnotationID == item.id)
    }
    
    @Test("Single transaction move undo")
    @MainActor
    func testMoveAnnotationSingleTransactionUndo() {
        let image = createBlankImage()
        let vm = EditorViewModel(baseImage: image)
        
        let initialItem = AnnotationItem(
            type: .rectangle(rect: CGRect(x: 10, y: 10, width: 40, height: 40), isFilled: false),
            color: .red,
            strokeWidth: 2.0
        )
        
        vm.addAnnotation(initialItem)
        let initialUndoCount = vm.canUndo
        #expect(initialUndoCount)
        
        // Perform 5 incremental visual drag translations (does NOT add undo entries)
        for _ in 1...5 {
            vm.translateAnnotationLive(id: initialItem.id, delta: CGSize(width: 5, height: 5))
        }
        
        guard let movedItem = vm.annotations.first(where: { $0.id == initialItem.id }) else {
            Issue.record("Missing annotation")
            return
        }
        #expect(movedItem.boundingBox.origin.x == 35)
        #expect(movedItem.boundingBox.origin.y == 35)
        
        // Commit single transaction on drag end
        vm.commitMoveAnnotation(id: initialItem.id, from: initialItem, to: movedItem)
        
        // Undo move -> returns strictly to initial pre-drag position in ONE step!
        vm.undo()
        
        guard let undoneItem = vm.annotations.first(where: { $0.id == initialItem.id }) else {
            Issue.record("Missing annotation")
            return
        }
        #expect(undoneItem.boundingBox.origin.x == 10)
        #expect(undoneItem.boundingBox.origin.y == 10)
    }
    
    @Test("Deleting selection and undo")
    @MainActor
    func testDeleteSelectionUndo() {
        let image = createBlankImage()
        let vm = EditorViewModel(baseImage: image)
        
        let item = AnnotationItem(
            type: .text(rect: CGRect(x: 0, y: 0, width: 50, height: 20), text: "Test", fontSize: 14),
            color: .red,
            strokeWidth: 1.0
        )
        
        vm.addAnnotation(item)
        #expect(vm.annotations.count == 1)
        
        vm.deleteSelectedAnnotation()
        #expect(vm.annotations.isEmpty)

        vm.undo()
        #expect(vm.annotations.count == 1)
    }

    // MARK: - Export Size

    @Test("A new capture starts at native size and reports the capture's own dimensions")
    @MainActor
    func testExportSizeDefaultsToNativePerCapture() {
        let vm = EditorViewModel(baseImage: createBlankImage())

        #expect(vm.exportSize == .native)
        #expect(vm.flattenedPixelSize == CGSize(width: 200, height: 200))
        #expect(vm.resolvedExportSizeLabel == "200 × 200")
        #expect(vm.exportSizeErrorMessage == nil)

        // A second capture builds a fresh view model, so a size chosen earlier cannot leak into it.
        vm.exportSize = .percent(200)
        let nextCapture = EditorViewModel(baseImage: createBlankImage())
        #expect(nextCapture.exportSize == .native)
    }

    @Test("Resetting returns the export size to native")
    @MainActor
    func testResetExportSize() {
        let vm = EditorViewModel(baseImage: createBlankImage())

        vm.exportSize = .pixels(width: 640, height: 480)
        #expect(vm.resolvedExportSizeLabel == "640 × 480")

        vm.resetExportSize()
        #expect(vm.exportSize == .native)
        #expect(vm.resolvedExportSizeLabel == "200 × 200")
    }

    @Test("Resolved dimensions follow both the crop and the chosen size")
    @MainActor
    func testResolvedSizeFollowsCropAndSelection() {
        let vm = EditorViewModel(baseImage: createBlankImage())

        vm.setCropRect(CGRect(x: 50, y: 50, width: 100, height: 100))
        #expect(vm.flattenedPixelSize == CGSize(width: 100, height: 100))
        #expect(vm.resolvedExportSizeLabel == "100 × 100")

        vm.exportSize = .percent(50)
        #expect(vm.resolvedExportSizeLabel == "50 × 50")

        // Undoing the crop re-resolves against the full image without touching the export size.
        vm.undo()
        #expect(vm.exportSize == .percent(50))
        #expect(vm.resolvedExportSizeLabel == "100 × 100")
    }

    @Test("An invalid export size reports inline instead of producing a label")
    @MainActor
    func testInvalidExportSizeSurfacesMessage() {
        let vm = EditorViewModel(baseImage: createBlankImage())

        vm.exportSize = .pixels(width: 0, height: 480)
        #expect(vm.resolvedExportSizeLabel == nil)
        #expect(vm.exportSizeErrorMessage == ExportSizeError.invalidRequestedSize.errorDescription)

        vm.exportSize = .pixels(width: 30_000, height: 30_000)
        #expect(vm.resolvedExportSizeLabel == nil)
        #expect(vm.exportSizeErrorMessage?.contains("export limit") == true)

        vm.resetExportSize()
        #expect(vm.exportSizeErrorMessage == nil)
    }

    @Test("Choosing an export size is an output setting, not an undoable canvas edit")
    @MainActor
    func testExportSizeIsNotUndoable() {
        let vm = EditorViewModel(baseImage: createBlankImage())

        vm.exportSize = .percent(50)

        #expect(!vm.canUndo)
        #expect(vm.exportSize == .percent(50))
    }

    // MARK: Build 6

    @Test("Escape asks only when there are marks; an empty text box is not one")
    @MainActor
    func testHasMarks() {
        let vm = EditorViewModel(baseImage: createBlankImage())
        #expect(!vm.hasMarks)
        vm.addAnnotation(AnnotationItem(type: .text(rect: CGRect(x: 0, y: 0, width: 100, height: 40), text: "  ", fontSize: 24)))
        #expect(!vm.hasMarks)
        vm.addAnnotation(AnnotationItem(type: .arrow(start: .zero, end: CGPoint(x: 20, y: 20))))
        #expect(vm.hasMarks)
        vm.setCropRect(CGRect(x: 0, y: 0, width: 50, height: 50))
        vm.deleteSelectedAnnotation()
        #expect(!vm.hasMarks, "a crop alone is not a mark")
    }

    @Test("A resize drag is one undo step, however many live updates it had")
    @MainActor
    func testResizeIsOneUndoStep() {
        let vm = EditorViewModel(baseImage: createBlankImage())
        let original = AnnotationItem(type: .ellipse(rect: CGRect(x: 10, y: 10, width: 40, height: 40), isFilled: false))
        vm.addAnnotation(original)

        for x in stride(from: 60.0, through: 120.0, by: 10.0) {
            vm.resizeAnnotationLive(from: original, handle: .bottomRight, press: CGPoint(x: 50, y: 50), to: CGPoint(x: x, y: x))
        }
        let resized = vm.annotations[0]
        #expect(resized.editFrame == CGRect(x: 10, y: 10, width: 110, height: 110))
        vm.commitMoveAnnotation(id: original.id, from: original, to: resized, actionName: "Resize Annotation")
        #expect(vm.undoManager.undoActionName == "Resize Annotation")

        vm.undo()
        #expect(vm.annotations == [original])
        vm.redo()
        #expect(vm.annotations == [resized])
        vm.undo()
        vm.undo()
        #expect(vm.annotations.isEmpty, "the second undo removes the ellipse itself")
    }

    @Test("Repointing an arrow end is one undo step")
    @MainActor
    func testArrowEndMoveUndo() {
        let vm = EditorViewModel(baseImage: createBlankImage())
        let arrow = AnnotationItem(type: .arrow(start: CGPoint(x: 10, y: 10), end: CGPoint(x: 100, y: 100)))
        vm.addAnnotation(arrow)

        vm.resizeAnnotationLive(from: arrow, handle: .arrowEnd, press: CGPoint(x: 100, y: 100), to: CGPoint(x: 150, y: 20))
        vm.resizeAnnotationLive(from: arrow, handle: .arrowEnd, press: CGPoint(x: 100, y: 100), to: CGPoint(x: 160, y: 30))
        let moved = vm.annotations[0]
        #expect(moved.type == .arrow(start: CGPoint(x: 10, y: 10), end: CGPoint(x: 160, y: 30)))
        vm.commitMoveAnnotation(id: arrow.id, from: arrow, to: moved, actionName: "Move Arrow End")

        vm.undo()
        #expect(vm.annotations[0].type == arrow.type)
        vm.redo()
        #expect(vm.annotations[0].type == moved.type)
    }

    @Test("With the select tool, picking a colour recolours the selected mark in one undo step")
    @MainActor
    func testPickColourRecolours() {
        let vm = EditorViewModel(baseImage: createBlankImage())
        let box = AnnotationItem(type: .rectangle(rect: CGRect(x: 0, y: 0, width: 40, height: 40), isFilled: false), color: .red)
        vm.addAnnotation(box)
        vm.activeTool = .select
        #expect(vm.selectedAnnotationID == box.id)

        vm.pickColour(.blue)
        #expect(vm.selectedColor == .blue)
        #expect(vm.annotations[0].color == .blue)

        vm.undo()
        #expect(vm.annotations[0].color == .red)
        #expect(vm.annotations.count == 1, "one undo step undid only the recolour")
        vm.redo()
        #expect(vm.annotations[0].color == .blue)

        // With nothing selected, only the colour for new marks changes.
        vm.selectedAnnotationID = nil
        vm.pickColour(.green)
        #expect(vm.annotations[0].color == .blue)
        #expect(vm.selectedColor == .green)
        #expect(vm.makeTextAnnotation(rect: .zero).color == .green)
    }

    @Test("A selected redaction stays black when a colour is picked")
    @MainActor
    func testPickColourSkipsRedaction() {
        let vm = EditorViewModel(baseImage: createBlankImage())
        vm.addAnnotation(AnnotationItem(type: .redaction(rect: CGRect(x: 0, y: 0, width: 40, height: 40)), color: .black))
        vm.activeTool = .select
        vm.undoManager.removeAllActions()
        vm.pickColour(.yellow)
        #expect(vm.annotations[0].color == .black)
        #expect(!vm.canUndo)
        #expect(vm.selectedColor == .yellow)
    }

    @Test("Text options change the selected text box, one undo step each, and the next one")
    @MainActor
    func testTextOptions() {
        let vm = EditorViewModel(baseImage: createBlankImage())
        #expect(vm.shownTextOptions.fontSize == 24)

        let text = vm.makeTextAnnotation(rect: CGRect(x: 0, y: 0, width: 120, height: 40))
        vm.addAnnotation(text)
        vm.activeTool = .select
        vm.setTextFontSize(48)
        vm.setTextFill(.yellow)
        vm.setTextBorder(true)

        let edited = vm.annotations[0]
        #expect(edited.type == .text(rect: CGRect(x: 0, y: 0, width: 120, height: 40), text: "", fontSize: 48))
        #expect(edited.textFill == .yellow)
        #expect(edited.textBorder)
        #expect(vm.shownTextOptions.fontSize == 48)

        vm.undo()
        #expect(!vm.annotations[0].textBorder)
        #expect(vm.annotations[0].textFill == .yellow)
        vm.undo()
        #expect(vm.annotations[0].textFill == nil)
        vm.undo()
        #expect(vm.annotations[0].type == text.type)

        // The next text box takes the options picked.
        let next = vm.makeTextAnnotation(rect: .zero)
        #expect(next.type == .text(rect: .zero, text: "", fontSize: 48))
        #expect(next.textFill == .yellow)
        #expect(next.textBorder)

        // Text options never touch a selected mark that is not text.
        let box = AnnotationItem(type: .rectangle(rect: CGRect(x: 0, y: 0, width: 10, height: 10), isFilled: false))
        vm.addAnnotation(box)
        vm.setTextFill(nil)
        #expect(vm.annotations[1] == box)
    }

    // MARK: Build 6 review fixes

    @Test("After drawing, picking for the next mark leaves the one just drawn as it was")
    @MainActor
    func testPickingAfterDrawingLeavesTheNewMark() {
        let vm = EditorViewModel(baseImage: createBlankImage())
        vm.activeTool = .arrow
        let arrow = AnnotationItem(type: .arrow(start: .zero, end: CGPoint(x: 50, y: 50)), color: .red)
        vm.addAnnotation(arrow)
        #expect(vm.selectedAnnotationID == arrow.id, "a new mark is still selected, for Delete")

        vm.pickColour(.green)
        #expect(vm.annotations[0].color == .red)
        #expect(vm.selectedColor == .green)
        #expect(!vm.canUndo || vm.undoManager.undoActionName != "Update Annotation")

        // The same for the last text box and the text options.
        vm.activeTool = .text
        let text = vm.makeTextAnnotation(rect: CGRect(x: 0, y: 0, width: 300, height: 40))
        vm.addAnnotation(text)
        vm.setTextFontSize(72)
        vm.setTextFill(.yellow)
        vm.setTextBorder(true)
        #expect(vm.annotations[1] == text)
        let next = vm.makeTextAnnotation(rect: .zero)
        #expect(next.type == .text(rect: .zero, text: "", fontSize: 72))
        #expect(next.textFill == .yellow)
        #expect(next.textBorder)
        #expect(next.color == .green)
    }

    @Test("Options picked while typing apply to the box being typed into")
    @MainActor
    func testOptionsApplyWhileTyping() {
        let vm = EditorViewModel(baseImage: createBlankImage())
        vm.activeTool = .text
        let text = vm.makeTextAnnotation(rect: CGRect(x: 0, y: 0, width: 150, height: 40))
        vm.addAnnotation(text)
        vm.beginTextEditing(text.id)
        vm.pickColour(.blue)
        vm.setTextFill(.white)
        #expect(vm.annotations[0].color == .blue)
        #expect(vm.annotations[0].textFill == .white)
    }

    @Test("Changing size, fill or border keeps one-line text on one line")
    @MainActor
    func testTextOptionsRefit() {
        let vm = EditorViewModel(baseImage: createBlankImage(width: 2000))
        vm.activeTool = .select
        let rect = CGRect(x: 10, y: 10, width: 10, height: 40)
        let fitted = TextBoxLayout.fittedRect(rect: rect, text: "Ship it", fontSize: 24, boxed: false, maxX: 2000)
        let item = AnnotationItem(type: .text(rect: fitted, text: "Ship it", fontSize: 24))
        vm.addAnnotation(item)

        vm.setTextBorder(true)
        guard case .text(let bordered, _, _) = vm.annotations[0].type else { Issue.record("Expected text"); return }
        #expect(TextBoxLayout.fitsOnOneLine(rect: bordered, text: "Ship it", fontSize: 24, boxed: true))

        vm.setTextFontSize(72)
        guard case .text(let larger, _, _) = vm.annotations[0].type else { Issue.record("Expected text"); return }
        #expect(larger.width > bordered.width)
        #expect(TextBoxLayout.fitsOnOneLine(rect: larger, text: "Ship it", fontSize: 72, boxed: true))

        // Text the person wrapped on purpose stays wrapped.
        let wrapped = AnnotationItem(type: .text(rect: CGRect(x: 10, y: 100, width: 60, height: 40), text: "Ship it today", fontSize: 24))
        vm.addAnnotation(wrapped)
        vm.setTextFill(.yellow)
        guard case .text(let stillWrapped, _, _) = vm.annotations[1].type else { Issue.record("Expected text"); return }
        #expect(stillWrapped.width == 60)
    }

    @Test("Ending typing keeps the text; text being typed counts as a mark")
    @MainActor
    func testTypingIsNeverLost() {
        let vm = EditorViewModel(baseImage: createBlankImage(width: 2000))
        vm.activeTool = .text
        let text = vm.makeTextAnnotation(rect: CGRect(x: 0, y: 0, width: 120, height: 40))
        vm.addAnnotation(text)
        vm.beginTextEditing(text.id)
        #expect(!vm.hasMarks)
        vm.editingText = "Ship it"
        #expect(vm.hasMarks, "Escape now asks instead of closing")

        vm.commitTextEditing()
        #expect(vm.editingTextID == nil)
        guard case .text(let rect, let typed, _) = vm.annotations[0].type else { Issue.record("Expected text"); return }
        #expect(typed == "Ship it")
        #expect(TextBoxLayout.fitsOnOneLine(rect: rect, text: "Ship it", fontSize: 24, boxed: false))
        #expect(vm.hasMarks)
    }

    @Test("Pressing a handle without moving changes nothing and records no undo step")
    @MainActor
    func testHandlePressWithoutMoving() {
        let vm = EditorViewModel(baseImage: createBlankImage())
        let text = AnnotationItem(type: .text(rect: CGRect(x: 10, y: 10, width: 200, height: 10), text: "Hi", fontSize: 24))
        vm.addAnnotation(text)
        vm.undoManager.removeAllActions()

        // Pressed 3 px inside the corner: the corner does not jump to the pointer.
        let corner = text.handlePositions.first { $0.handle == .bottomRight }!.point
        let press = CGPoint(x: corner.x - 3, y: corner.y - 3)
        vm.resizeAnnotationLive(from: text, handle: .bottomRight, press: press, to: press)
        #expect(vm.annotations[0] == text)
        vm.commitMoveAnnotation(id: text.id, from: text, to: vm.annotations[0], actionName: "Resize Annotation")
        #expect(!vm.canUndo)

        // Moving keeps the press offset.
        vm.resizeAnnotationLive(from: text, handle: .bottomRight, press: press, to: CGPoint(x: press.x + 20, y: press.y))
        #expect(vm.annotations[0].editFrame?.maxX == corner.x + 20)
    }
}
