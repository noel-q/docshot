import Foundation
import CoreGraphics
import AppKit
import SwiftUI

@MainActor
public final class EditorViewModel: ObservableObject {
    @Published public var baseImage: CGImage
    @Published public var annotations: [AnnotationItem] = []
    @Published public var selectedAnnotationID: UUID?
    @Published public var activeTool: AnnotationTool = .arrow
    @Published public var selectedColor: CodableColor = .red
    @Published public var selectedStrokeWidth: CGFloat = 4.0
    @Published public var cropRect: CGRect?

    /// Text options for the next text box, and for the selected one (build 6).
    @Published public private(set) var textFontSize: CGFloat = TextBoxLayout.defaultFontSize
    @Published public private(set) var textFill: CodableColor?
    @Published public private(set) var textBorder: Bool = false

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

    public init(baseImage: CGImage, captureID: UUID? = nil, state: CaptureEditorState? = nil) {
        self.baseImage = baseImage
        self.captureID = captureID
        if let state {
            self.annotations = state.annotations
            self.cropRect = state.cropRect
        }
        self.undoManager.groupsByEvent = false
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
    
    public func addAnnotation(_ item: AnnotationItem) {
        undoManager.beginUndoGrouping()
        self.annotations.append(item)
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
        
        undoManager.beginUndoGrouping()
        self.annotations.remove(at: index)
        if self.selectedAnnotationID == id {
            self.selectedAnnotationID = nil
        }
        
        undoManager.registerUndo(withTarget: self) { target in
            target.addAnnotation(deletedItem)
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

    // MARK: - Colour and text options

    /// Picks the colour for new marks. The mark being styled (see `styledAnnotation`) takes it
    /// too, as one undo step. A redaction stays black.
    public func pickColour(_ colour: CodableColor) {
        selectedColor = colour
        guard var item = styledAnnotation, item.takesColour, item.color != colour else { return }
        item.color = colour
        updateAnnotation(item)
    }

    public var selectedAnnotation: AnnotationItem? {
        guard let selectedAnnotationID else { return nil }
        return annotations.first { $0.id == selectedAnnotationID }
    }

    /// The mark a picked colour or text option changes as well as the next mark: the text box
    /// being typed into, or the selection while the select tool is active. A mark just drawn
    /// with another tool stays as drawn, so picking for the next one never changes it.
    public var styledAnnotation: AnnotationItem? {
        if let editingTextID, let item = annotations.first(where: { $0.id == editingTextID }) {
            return item
        }
        return activeTool == .select ? selectedAnnotation : nil
    }

    /// The styled mark when it is a text box.
    public var styledTextAnnotation: AnnotationItem? {
        guard let item = styledAnnotation, case .text = item.type else { return nil }
        return item
    }

    /// What the text options show: the styled text box, otherwise the options for the next.
    public var shownTextOptions: (fontSize: CGFloat, fill: CodableColor?, border: Bool) {
        if let item = styledTextAnnotation, case .text(_, _, let fontSize) = item.type {
            return (fontSize, item.textFill, item.textBorder)
        }
        return (textFontSize, textFill, textBorder)
    }

    public func setTextFontSize(_ size: CGFloat) {
        textFontSize = size
        updateSelectedText { item in
            if case .text(let rect, let text, _) = item.type {
                item.type = .text(rect: rect, text: text, fontSize: size)
            }
        }
    }

    public func setTextFill(_ fill: CodableColor?) {
        textFill = fill
        updateSelectedText { $0.textFill = fill }
    }

    public func setTextBorder(_ border: Bool) {
        textBorder = border
        updateSelectedText { $0.textBorder = border }
    }

    /// A new, empty text box with the current colour and text options.
    public func makeTextAnnotation(rect: CGRect) -> AnnotationItem {
        AnnotationItem(
            type: .text(rect: rect, text: "", fontSize: textFontSize),
            color: selectedColor,
            strokeWidth: selectedStrokeWidth,
            textFill: textFill,
            textBorder: textBorder
        )
    }

    /// Applies a text option to the styled text box as one undo step. Text that sat on one
    /// line still does afterwards: the box widens for a larger size or a new fill or border.
    private func updateSelectedText(_ change: (inout AnnotationItem) -> Void) {
        guard var item = styledTextAnnotation, case .text(let oldRect, let text, let oldSize) = item.type else { return }
        let before = item
        change(&item)
        if case .text(let rect, _, let fontSize) = item.type,
           TextBoxLayout.fitsOnOneLine(rect: oldRect, text: text, fontSize: oldSize, boxed: before.isBoxedText) {
            let fitted = TextBoxLayout.fittedRect(
                rect: rect, text: text, fontSize: fontSize, boxed: item.isBoxedText, maxX: CGFloat(baseImage.width)
            )
            item.type = .text(rect: fitted, text: text, fontSize: fontSize)
        }
        if item != before {
            updateAnnotation(item)
        }
    }

    // MARK: - Typing into a text box

    /// Starts typing into a new text box.
    public func beginTextEditing(_ id: UUID) {
        editingTextID = id
        editingText = ""
    }

    /// Ends typing: the text goes into its box, widened so it sits on one line (a click makes
    /// a narrow box). Return and Escape both end it, so typed text is never lost.
    public func commitTextEditing() {
        guard let id = editingTextID else { return }
        let text = editingText
        editingTextID = nil
        editingText = ""
        guard let index = annotations.firstIndex(where: { $0.id == id }),
              case .text(let rect, _, let fontSize) = annotations[index].type else { return }
        var item = annotations[index]
        let fitted = TextBoxLayout.fittedRect(
            rect: rect, text: text, fontSize: fontSize, boxed: item.isBoxedText, maxX: CGFloat(baseImage.width)
        )
        item.type = .text(rect: fitted, text: text, fontSize: fontSize)
        updateAnnotation(item)
    }
    
    public func updateAnnotation(_ item: AnnotationItem) {
        guard let index = annotations.firstIndex(where: { $0.id == item.id }) else { return }
        let oldItem = annotations[index]
        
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
