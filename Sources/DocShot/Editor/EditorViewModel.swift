import Foundation
import CoreGraphics
import AppKit
import SwiftUI

@MainActor
public final class EditorViewModel: ObservableObject {
    @Published public var baseImage: CGImage
    @Published public var annotations: [AnnotationItem] = []
    @Published public var selectedAnnotationID: UUID?
    /// Choosing a drawing tool lets go of the mark just drawn; choosing select keeps it.
    @Published public var activeTool: AnnotationTool = .arrow {
        didSet {
            guard activeTool != oldValue else { return }
            if editingTextID != nil { commitTextEditing() }
            if activeTool != .select { selectedAnnotationID = nil }
        }
    }
    @Published public var cropRect: CGRect?

    /// The options for the next mark. DocShot remembers them between captures.
    @Published public private(set) var nextStyle: MarkStyle
    /// The mark or crop being drawn. It joins the picture when the button is let go.
    @Published public private(set) var draft: AnnotationItem?
    @Published public private(set) var cropDraft: CGRect?

    /// The text box being typed into, and what has been typed so far. Nothing reaches the
    /// mark until typing ends (Return, or Escape).
    @Published public var editingTextID: UUID?
    @Published public var editingText: String = ""

    /// Output size for the next Copy/Save. Editing always stays at native resolution, and this
    /// is deliberately not undoable and not persisted: every capture starts at `.native`.
    @Published public var exportSize: ExportSize = .native

    public let undoManager = UndoManager()

    /// The Captures entry this editor works on, when reopened from Captures (C4).
    public var captureID: UUID?

    private var markDrag: MarkDrag?
    /// Where the press that is drawing something new began.
    private var drawStart: CGPoint?
    /// The slider drag in progress and the mark it changes, so all of it undoes in one step.
    private var styleGroup: String?

    /// - Parameter history: what was drawn on the capture screen, with everything undone and
    ///   undoable there, so undo carries on where it left off.
    public init(
        baseImage: CGImage,
        captureID: UUID? = nil,
        state: CaptureEditorState? = nil,
        history: MarkHistory? = nil,
        style: MarkStyle = MarkStyle()
    ) {
        self.baseImage = baseImage
        self.captureID = captureID
        self.nextStyle = style
        self.undoManager.groupsByEvent = false
        if let state {
            self.annotations = state.annotations
            self.cropRect = state.cropRect
        }
        if let history { load(history) }
    }

    /// Replays the history into the undo manager: every past state in order, then the undone
    /// ones, then back to now.
    private func load(_ history: MarkHistory) {
        let undone = Array(history.redo.reversed())
        let states = history.undo + [history.marks] + undone
        annotations = states[0]
        for state in states.dropFirst() { replaceAnnotations(with: state) }
        for _ in undone { undo() }
    }

    private func replaceAnnotations(with marks: [AnnotationItem]) {
        let before = annotations
        undoManager.beginUndoGrouping()
        annotations = marks
        undoManager.registerUndo(withTarget: self) { target in
            target.replaceAnnotations(with: before)
        }
        undoManager.setActionName("Edit Annotations")
        undoManager.endUndoGrouping()
    }

    /// What Captures keeps when the editor closes.
    public var captureState: CaptureEditorState {
        CaptureEditorState(annotations: annotations, cropRect: cropRect)
    }
    
    /// Whether closing would lose something the person drew. An empty text box is not a mark;
    /// text still being typed is.
    public var hasMarks: Bool {
        if editingTextID != nil, !editingText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return true
        }
        return annotations.contains { item in
            if case .text(_, let text, _) = item.type {
                return !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            }
            return true
        }
    }

    // MARK: - Annotation Operations
    
    /// - Parameter index: where it goes among the marks, on top of them all by default. Undoing
    ///   a delete puts a mark back where it was, so steps get their numbers back.
    public func addAnnotation(_ item: AnnotationItem, at index: Int? = nil) {
        styleGroup = nil
        undoManager.beginUndoGrouping()
        self.annotations.insert(item, at: min(index ?? annotations.count, annotations.count))
        self.selectedAnnotationID = item.id
        
        undoManager.registerUndo(withTarget: self) { target in
            target.deleteAnnotation(id: item.id)
        }
        undoManager.setActionName("Add Annotation")
        undoManager.endUndoGrouping()
    }
    
    public func deleteAnnotation(id: UUID) {
        guard let index = annotations.firstIndex(where: { $0.id == id }) else { return }
        let deletedItem = annotations[index]
        styleGroup = nil

        undoManager.beginUndoGrouping()
        self.annotations.remove(at: index)
        if self.selectedAnnotationID == id {
            self.selectedAnnotationID = nil
        }
        
        undoManager.registerUndo(withTarget: self) { target in
            target.addAnnotation(deletedItem, at: index)
        }
        undoManager.setActionName("Delete Annotation")
        undoManager.endUndoGrouping()
    }
    
    public func deleteSelectedAnnotation() {
        guard let selectedID = selectedAnnotationID else { return }
        deleteAnnotation(id: selectedID)
    }
    
    /// Live visual drag translation (does NOT touch UndoManager during drag)
    public func translateAnnotationLive(id: UUID, delta: CGSize) {
        guard let index = annotations.firstIndex(where: { $0.id == id }) else { return }
        var item = annotations[index]
        item.translate(by: delta)
        annotations[index] = item
    }
    
    /// Live visual resize or repoint during a handle drag (does NOT touch UndoManager).
    /// `original` is the mark as it was when the drag began, `press` where the drag began:
    /// the handle keeps its offset from the pointer, and nothing changes until it moves.
    public func resizeAnnotationLive(from original: AnnotationItem, handle: AnnotationHandle, press: CGPoint, to point: CGPoint) {
        guard let index = annotations.firstIndex(where: { $0.id == original.id }) else { return }
        annotations[index] = original.resized(handle, draggedFrom: press, to: point)
    }

    /// Commits a completed move or resize as a SINGLE undoable transaction
    public func commitMoveAnnotation(
        id: UUID,
        from oldItem: AnnotationItem,
        to newItem: AnnotationItem,
        actionName: String = "Move Annotation"
    ) {
        guard oldItem != newItem else { return }
        styleGroup = nil

        undoManager.beginUndoGrouping()
        if let index = annotations.firstIndex(where: { $0.id == id }) {
            annotations[index] = newItem
        }

        undoManager.registerUndo(withTarget: self) { target in
            target.commitMoveAnnotation(id: id, from: newItem, to: oldItem, actionName: actionName)
        }
        undoManager.setActionName(actionName)
        undoManager.endUndoGrouping()
    }

    // MARK: - Options

    public var selectedAnnotation: AnnotationItem? {
        guard let selectedAnnotationID else { return nil }
        return annotations.first { $0.id == selectedAnnotationID }
    }

    /// The mark an option changes as well as the next mark: the text box being typed into, or
    /// the selected mark. A mark just drawn stays selected, so its options can still be put
    /// right; Escape, another tool or the next mark lets go of it.
    public var styledAnnotation: AnnotationItem? {
        if let editingTextID, let item = annotations.first(where: { $0.id == editingTextID }) {
            return item
        }
        return selectedAnnotation
    }

    /// The kind of mark whose options to show: the styled mark's, otherwise the active tool's.
    public var styledTool: AnnotationTool? {
        styledAnnotation?.tool ?? (activeTool.drawsMarks ? activeTool : nil)
    }

    public var shownStyle: MarkStyle { styledAnnotation?.style ?? nextStyle }

    public var selectedColor: CodableColor { nextStyle.colour }

    /// Changes the options for the next mark and for the styled one, as one undo step. Changes
    /// that share a `group`, such as one drag of a slider, undo together.
    public func setStyle(group: String? = nil, _ change: (inout MarkStyle) -> Void) {
        change(&nextStyle)
        guard let item = styledAnnotation else { return }
        var style = item.style
        change(&style)
        let restyled = item.restyled(style, maxX: CGFloat(baseImage.width))
        guard restyled != item else { return }
        let key = group.map { "\($0) \(item.id)" }
        if key != nil, key == styleGroup, let index = annotations.firstIndex(where: { $0.id == item.id }) {
            // The step already on the stack goes back to before the drag.
            annotations[index] = restyled
        } else {
            updateAnnotation(restyled)
            styleGroup = key
        }
    }

    /// Picks the colour for new marks and for the styled mark. A redaction stays black.
    public func pickColour(_ colour: CodableColor) { setStyle { $0.colour = colour } }

    public func setTextFontSize(_ size: CGFloat) { setStyle { $0.fontSize = size } }

    public func setTextFill(_ fill: CodableColor?) { setStyle { $0.textFill = fill } }

    public func setTextBorder(_ border: Bool) { setStyle { $0.textBorder = border } }

    /// [ and ]: one step smaller or larger. False when the tool or mark has no size.
    @discardableResult
    public func changeSize(larger: Bool) -> Bool {
        guard let limit = styledTool?.sizeLimit else { return false }
        var style = shownStyle
        style.step(limit, larger: larger)
        setStyle { $0[limit] = style[limit] }
        return true
    }

    /// Cmd+Shift+> and Cmd+Shift+<. False unless text is being typed, selected or next.
    @discardableResult
    public func stepTextSize(larger: Bool) -> Bool {
        guard styledTool == .text else { return false }
        setTextFontSize(MarkStyle.nextTextSize(after: shownStyle.fontSize, larger: larger))
        return true
    }

    /// A new, empty text box with the current colour and text options.
    public func makeTextAnnotation(rect: CGRect) -> AnnotationItem {
        AnnotationItem.text("", in: rect, style: nextStyle)
    }

    // MARK: - Pointer

    /// What a press at `point` would act on, for the cursor.
    public func pointerTarget(at point: CGPoint, unit: CGFloat) -> CanvasPointerTarget {
        MarkDrag.begin(at: point, tool: activeTool, marks: annotations, selectedID: selectedAnnotationID, unit: unit)?
            .pointerTarget ?? .none
    }

    /// A press on the canvas: on a handle of the selected mark it resizes, repoints or turns it;
    /// on the mark it moves it; elsewhere it starts what the active tool draws. Command always
    /// draws. `unit` is how many image pixels one screen point covers.
    public func pointerPressed(at point: CGPoint, modifiers: CaptureModifiers = [], unit: CGFloat = 1) {
        guard editingTextID == nil else { return }
        if activeTool == .select || !modifiers.contains(.command),
           let drag = MarkDrag.begin(at: point, tool: activeTool, marks: annotations, selectedID: selectedAnnotationID, unit: unit) {
            selectedAnnotationID = drag.original.id
            markDrag = drag
            return
        }
        if activeTool != .crop { selectedAnnotationID = nil }
        if activeTool == .step {
            addAnnotation(AnnotationItem.step(at: point, style: nextStyle))
            return
        }
        drawStart = point
        draft = AnnotationItem.started(with: activeTool, at: point, style: nextStyle)
    }

    public func pointerDragged(to point: CGPoint, modifiers: CaptureModifiers = []) {
        let constrained = modifiers.contains(.shift)
        if let markDrag {
            guard let index = annotations.firstIndex(where: { $0.id == markDrag.original.id }) else { return }
            annotations[index] = markDrag.dragged(to: point, constrained: constrained)
        } else if let drawStart {
            draft = draft?.drawn(from: drawStart, to: point, constrained: constrained)
            if activeTool == .crop { cropDraft = CaptureGeometry.rect(from: drawStart, to: point) }
        }
    }

    public func pointerReleased(at point: CGPoint, modifiers: CaptureModifiers = [], unit: CGFloat = 1) {
        pointerDragged(to: point, modifiers: modifiers)
        defer {
            markDrag = nil
            drawStart = nil
            draft = nil
            cropDraft = nil
        }
        if let markDrag {
            // One undo step for the whole drag, whatever it did.
            let id = markDrag.original.id
            guard let now = annotations.first(where: { $0.id == id }) else { return }
            commitMoveAnnotation(id: id, from: markDrag.original, to: now, actionName: markDrag.actionName)
            return
        }
        guard let drawStart else { return }
        if let draft {
            if !draft.isStray(within: 5 * unit) { addAnnotation(draft) }
        } else if activeTool == .crop {
            let rect = CaptureGeometry.rect(from: drawStart, to: point)
            if rect.width > 20 && rect.height > 20 { setCropRect(rect) }
        } else if activeTool == .text {
            let rect = CaptureGeometry.rect(from: drawStart, to: point)
            let item = makeTextAnnotation(rect: CGRect(
                x: drawStart.x, y: drawStart.y, width: max(rect.width, 120), height: max(rect.height, 40)
            ))
            addAnnotation(item)
            beginTextEditing(item.id)
        }
    }

    /// Opens the text under a double-click again: any text with the select tool, otherwise only
    /// the one just drawn.
    @discardableResult
    public func editText(at point: CGPoint, unit: CGFloat = 1) -> Bool {
        let hit = annotations.last { $0.contains(point, tolerance: MarkDrag.grabDistance * unit) }
        guard let hit, hit.tool == .text, activeTool == .select || hit.id == selectedAnnotationID else { return false }
        markDrag = nil
        selectedAnnotationID = hit.id
        beginTextEditing(hit.id)
        return true
    }

    /// Moves the selected mark by whole pixels. False when nothing is selected.
    @discardableResult
    public func nudgeSelected(dx: Int, dy: Int) -> Bool {
        guard let item = selectedAnnotation else { return false }
        var moved = item
        moved.translate(by: CGSize(width: dx, height: dy))
        commitMoveAnnotation(id: item.id, from: item, to: moved)
        return true
    }

    // MARK: - Typing into a text box

    /// Starts typing into a text box: a new one, or one opened again.
    public func beginTextEditing(_ id: UUID) {
        guard case .text(_, let text, _)? = annotations.first(where: { $0.id == id })?.type else { return }
        editingText = text
        editingTextID = id
    }

    /// Ends typing: the text goes into its box, widened so it sits on one line (a click makes
    /// a narrow box). Return and Escape both end it, so typed text is never lost. A box left
    /// empty goes, or it would sit unseen on the picture and catch the next press.
    public func commitTextEditing() {
        guard let id = editingTextID else { return }
        let text = editingText
        editingTextID = nil
        editingText = ""
        guard let item = annotations.first(where: { $0.id == id }) else { return }
        if text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            deleteAnnotation(id: id)
        } else {
            updateAnnotation(item.reworded(text, maxX: CGFloat(baseImage.width)))
        }
    }
    
    public func updateAnnotation(_ item: AnnotationItem) {
        guard let index = annotations.firstIndex(where: { $0.id == item.id }) else { return }
        let oldItem = annotations[index]
        styleGroup = nil

        undoManager.beginUndoGrouping()
        self.annotations[index] = item
        
        undoManager.registerUndo(withTarget: self) { target in
            target.updateAnnotation(oldItem)
        }
        undoManager.setActionName("Update Annotation")
        undoManager.endUndoGrouping()
    }
    
    public func setCropRect(_ rect: CGRect?) {
        let oldCrop = self.cropRect
        
        undoManager.beginUndoGrouping()
        self.cropRect = rect
        
        undoManager.registerUndo(withTarget: self) { target in
            target.setCropRect(oldCrop)
        }
        undoManager.setActionName("Crop Image")
        undoManager.endUndoGrouping()
    }
    
    // MARK: - Export Size

    /// Pixel dimensions the current crop flattens to, before any export resizing.
    public var flattenedPixelSize: CGSize {
        ImageRenderer.flattenedPixelSize(
            baseWidth: baseImage.width,
            baseHeight: baseImage.height,
            cropRect: cropRect
        )
    }

    /// The output dimensions the current selection would produce, or why it cannot.
    public var resolvedExportSize: Result<CGSize, ExportSizeError> {
        exportSize.resolve(sourceSize: flattenedPixelSize)
    }

    /// Output dimensions to show before Copy/Save, e.g. "1920 × 1080". Nil when the size is invalid.
    public var resolvedExportSizeLabel: String? {
        guard case .success(let size) = resolvedExportSize else { return nil }
        return "\(Int(size.width)) × \(Int(size.height))"
    }

    /// A human-readable reason the current export size cannot be used, if any.
    public var exportSizeErrorMessage: String? {
        guard case .failure(let error) = resolvedExportSize else { return nil }
        return error.errorDescription
    }

    /// Returns the export size to native. Called for every new capture; a new editor session
    /// already constructs a fresh view model, so this exists for explicit in-session resets.
    public func resetExportSize() {
        exportSize = .native
    }

    // MARK: - Undo / Redo Helpers
    
    public var canUndo: Bool {
        undoManager.canUndo
    }
    
    public var canRedo: Bool {
        undoManager.canRedo
    }
    
    public func undo() {
        if undoManager.canUndo {
            undoManager.undo()
        }
    }
    
    public func redo() {
        if undoManager.canRedo {
            undoManager.redo()
        }
    }
    
    // MARK: - Export Flattened PNG Data
    
    /// Renders the export image away from the UI actor so large Retina captures do not stall the editor.
    /// Routed through ExportService so it honours the selected export size like Copy and Save do.
    public func renderPNGData() async -> Data? {
        return await ExportService.shared.exportPNG(
            baseImage: baseImage,
            annotations: annotations,
            cropRect: cropRect,
            exportSize: exportSize
        )
    }
}
