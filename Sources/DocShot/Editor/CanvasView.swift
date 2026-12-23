import SwiftUI
import AppKit

public struct CanvasView: View {
    @ObservedObject var viewModel: EditorViewModel

    @State private var activeDragStart: CGPoint?
    @State private var lastDragLocation: CGPoint?
    @State private var preMoveItemState: AnnotationItem?
    /// What a select-tool drag does: move the mark, or drag one of its handles.
    @State private var selectDrag: SelectDrag?
    @State private var freehandPoints: [CGPoint] = []
    @FocusState private var isTextFieldFocused: Bool

    private enum SelectDrag: Equatable {
        case move
        case handle(AnnotationHandle)
    }

    /// How close the pointer must be to a handle or an arrow's line, in screen points.
    private static let grabDistance: CGFloat = 8

    public init(viewModel: EditorViewModel) {
        self.viewModel = viewModel
    }

    private var imageWidth: CGFloat { CGFloat(viewModel.baseImage.width) }
    private var imageHeight: CGFloat { CGFloat(viewModel.baseImage.height) }

    public var body: some View {
        GeometryReader { geometry in
            let canvasScale = min(geometry.size.width / imageWidth, geometry.size.height / imageHeight, 1.0)
            let displayedWidth = imageWidth * canvasScale
            let displayedHeight = imageHeight * canvasScale

            ZStack {
                Quiet.canvas
                    .ignoresSafeArea()

                // Base Image
                ZStack(alignment: .topLeading) {
                    Image(nsImage: NSImage(cgImage: viewModel.baseImage, size: NSSize(width: imageWidth, height: imageHeight)))
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .frame(width: displayedWidth, height: displayedHeight)
                        .shadow(color: .black.opacity(0.2), radius: 10, x: 0, y: 4)

                    // A redaction must completely conceal its contents. Visual effects such as
                    // blur and pixelation are not a safe substitute.
                    ForEach(viewModel.annotations) { item in
                        if case .redaction(let rect) = item.type {
                            let norm = DisplayGeometry.normalizeRect(rect)
                            Rectangle()
                                .fill(Color.black)
                                .frame(width: norm.width * canvasScale, height: norm.height * canvasScale)
                                .position(
                                    x: (norm.origin.x + norm.width / 2) * canvasScale,
                                    y: (norm.origin.y + norm.height / 2) * canvasScale
                                )
                        }
                    }

                    // Render Vector Annotations
                    ForEach(viewModel.annotations) { item in
                        renderAnnotationItem(item, canvasScale: canvasScale)
                    }

                    // The selected mark's outline and handles, above every mark.
                    if let selected = viewModel.selectedAnnotation, selected.id != viewModel.editingTextID {
                        selectionChrome(for: selected, canvasScale: canvasScale)
                    }

                    // Active drawing preview shape
                    if let start = activeDragStart, let current = lastDragLocation {
                        renderActiveDrawingShape(start: start, current: current, canvasScale: canvasScale)
                    }

                    // Inline Text Editor Overlay
                    if let textID = viewModel.editingTextID,
                       let item = viewModel.annotations.first(where: { $0.id == textID }),
                       case .text(_, _, let fontSize) = item.type {
                        let frame = item.boundingBox
                        let padding = max(TextBoxLayout.padding(fontSize: fontSize, boxed: item.isBoxedText) * canvasScale, 4)
                        TextField("Type text…", text: $viewModel.editingText, onCommit: {
                            viewModel.commitTextEditing()
                        })
                        .textFieldStyle(.plain)
                        .focused($isTextFieldFocused)
                        .font(.system(size: fontSize * canvasScale, weight: .bold))
                        .foregroundColor(item.color.swiftUIColor)
                        .padding(padding)
                        .background(item.textFill?.swiftUIColor ?? Color.white.opacity(0.9))
                        .overlay {
                            if item.textBorder {
                                Rectangle().strokeBorder(
                                    item.color.swiftUIColor,
                                    lineWidth: TextBoxLayout.borderWidth(fontSize: fontSize) * canvasScale
                                )
                            }
                        }
                        .frame(width: max(frame.width * canvasScale, 100), height: max(frame.height * canvasScale, 30))
                        .position(
                            x: (frame.origin.x + frame.width / 2) * canvasScale,
                            y: (frame.origin.y + frame.height / 2) * canvasScale
                        )
                        .onAppear {
                            // A text annotation is immediately editable; requiring
                            // a second click made typing appear to do nothing.
                            DispatchQueue.main.async {
                                isTextFieldFocused = true
                            }
                        }
                    }

                    // Crop Box Overlay
                    if let crop = viewModel.cropRect {
                        let norm = DisplayGeometry.normalizeRect(crop)
                        Rectangle()
                            .stroke(Color.yellow, style: StrokeStyle(lineWidth: 2, dash: [6]))
                            .frame(width: norm.width * canvasScale, height: norm.height * canvasScale)
                            .position(
                                x: (norm.origin.x + norm.width / 2) * canvasScale,
                                y: (norm.origin.y + norm.height / 2) * canvasScale
                            )
                    }
                }
                .frame(width: displayedWidth, height: displayedHeight)
                .contentShape(Rectangle())
                #if DEBUG
                .background(GeometryReader { proxy in
                    Color.clear
                        .onAppear { EditorDebugState.canvasFrame = proxy.frame(in: .global); EditorDebugState.canvasScale = canvasScale }
                        .onChange(of: proxy.frame(in: .global)) { _, frame in
                            EditorDebugState.canvasFrame = frame
                            EditorDebugState.canvasScale = canvasScale
                        }
                })
                #endif
                .onContinuousHover(coordinateSpace: .local) { phase in
                    switch phase {
                    case .active(let location):
                        guard viewModel.editingTextID == nil, activeDragStart == nil else { return }
                        updateCursor(at: CGPoint(x: location.x / canvasScale, y: location.y / canvasScale), canvasScale: canvasScale)
                    case .ended:
                        if activeDragStart == nil { NSCursor.arrow.set() }
                    }
                }
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { value in
                            guard viewModel.editingTextID == nil else { return }
                            let locInImage = CGPoint(
                                x: value.location.x / canvasScale,
                                y: value.location.y / canvasScale
                            )
                            let startInImage = CGPoint(
                                x: value.startLocation.x / canvasScale,
                                y: value.startLocation.y / canvasScale
                            )

                            if activeDragStart == nil {
                                // Clicking the canvas takes focus back from the export size
                                // fields, so the tool keys work again.
                                if let window = NSApp.keyWindow, window.firstResponder is NSText {
                                    window.makeFirstResponder(nil)
                                }
                                activeDragStart = startInImage
                                lastDragLocation = startInImage

                                if viewModel.activeTool == .select {
                                    beginSelectDrag(at: startInImage, canvasScale: canvasScale)
                                } else if viewModel.activeTool == .highlighter {
                                    freehandPoints = [startInImage]
                                }
                            }

                            let prev = lastDragLocation ?? startInImage
                            let stepDelta = CGSize(width: locInImage.x - prev.x, height: locInImage.y - prev.y)
                            lastDragLocation = locInImage

                            if viewModel.activeTool == .highlighter {
                                freehandPoints.append(locInImage)
                            } else if viewModel.activeTool == .select, let selectedID = viewModel.selectedAnnotationID {
                                switch selectDrag {
                                case .move:
                                    viewModel.translateAnnotationLive(id: selectedID, delta: stepDelta)
                                case .handle(let handle):
                                    if let original = preMoveItemState {
                                        viewModel.resizeAnnotationLive(from: original, handle: handle, press: startInImage, to: locInImage)
                                    }
                                case nil:
                                    break
                                }
                            }
                        }
                        .onEnded { value in
                            defer {
                                activeDragStart = nil
                                lastDragLocation = nil
                                preMoveItemState = nil
                                selectDrag = nil
                                freehandPoints.removeAll()
                            }

                            guard let start = activeDragStart, let current = lastDragLocation else { return }
                            let minX = min(start.x, current.x)
                            let minY = min(start.y, current.y)
                            let width = abs(current.x - start.x)
                            let height = abs(current.y - start.y)
                            let shapeRect = CGRect(x: minX, y: minY, width: width, height: height)

                            switch viewModel.activeTool {
                            case .select:
                                // One undo step for the whole drag, whether it moved or resized.
                                if let selectedID = viewModel.selectedAnnotationID,
                                   let initial = preMoveItemState,
                                   let currentItem = viewModel.annotations.first(where: { $0.id == selectedID }) {
                                    let actionName: String
                                    switch selectDrag {
                                    case .handle(let handle): actionName = handle.isArrowEnd ? "Move Arrow End" : "Resize Annotation"
                                    default: actionName = "Move Annotation"
                                    }
                                    viewModel.commitMoveAnnotation(id: selectedID, from: initial, to: currentItem, actionName: actionName)
                                }
                                updateCursor(at: current, canvasScale: canvasScale)

                            case .arrow:
                                if width > 5 || height > 5 {
                                    let item = AnnotationItem(
                                        type: .arrow(start: start, end: current),
                                        color: viewModel.selectedColor,
                                        strokeWidth: viewModel.selectedStrokeWidth
                                    )
                                    viewModel.addAnnotation(item)
                                }

                            case .rectangle:
                                if width > 5 && height > 5 {
                                    let item = AnnotationItem(
                                        type: .rectangle(rect: shapeRect, isFilled: false),
                                        color: viewModel.selectedColor,
                                        strokeWidth: viewModel.selectedStrokeWidth
                                    )
                                    viewModel.addAnnotation(item)
                                }

                            case .ellipse:
                                if width > 5 && height > 5 {
                                    let item = AnnotationItem(
                                        type: .ellipse(rect: shapeRect, isFilled: false),
                                        color: viewModel.selectedColor,
                                        strokeWidth: viewModel.selectedStrokeWidth
                                    )
                                    viewModel.addAnnotation(item)
                                }

                            case .text:
                                let initialRect = CGRect(x: start.x, y: start.y, width: max(width, 120), height: max(height, 40))
                                let item = viewModel.makeTextAnnotation(rect: initialRect)
                                viewModel.addAnnotation(item)
                                viewModel.beginTextEditing(item.id)

                            case .highlighter:
                                if freehandPoints.count > 1 {
                                    let item = AnnotationItem(
                                        type: .highlighter(points: freehandPoints),
                                        color: viewModel.selectedColor,
                                        strokeWidth: viewModel.selectedStrokeWidth
                                    )
                                    viewModel.addAnnotation(item)
                                }

                            case .redaction:
                                if width > 5 && height > 5 {
                                    let item = AnnotationItem(
                                        type: .redaction(rect: shapeRect),
                                        color: .black,
                                        strokeWidth: 0
                                    )
                                    viewModel.addAnnotation(item)
                                }

                            case .line, .pen, .step, .blur, .pixelate, .eyedropper:
                                break

                            case .crop:
                                if width > 20 && height > 20 {
                                    viewModel.setCropRect(shapeRect)
                                }
                            }
                        }
                )
            }
            .frame(width: geometry.size.width, height: geometry.size.height)
        }
    }

    // MARK: Select tool

    private func pointerTarget(at point: CGPoint, canvasScale: CGFloat) -> CanvasPointerTarget {
        CanvasPointerTarget.resolve(
            at: point,
            annotations: viewModel.annotations,
            selectedID: viewModel.selectedAnnotationID,
            tolerance: Self.grabDistance / max(canvasScale, 0.01)
        )
    }

    /// A press with the select tool: on a handle of the selected mark it resizes (or repoints
    /// an arrow end); on a mark it selects and moves it; elsewhere it clears the selection.
    private func beginSelectDrag(at point: CGPoint, canvasScale: CGFloat) {
        let target = pointerTarget(at: point, canvasScale: canvasScale)
        #if DEBUG
        EditorDebugState.lastPress = (point, target)
        #endif
        switch target {
        case .handle(let id, let handle):
            preMoveItemState = viewModel.annotations.first { $0.id == id }
            selectDrag = .handle(handle)
        case .body(let id):
            viewModel.selectedAnnotationID = id
            preMoveItemState = viewModel.annotations.first { $0.id == id }
            selectDrag = .move
            NSCursor.closedHand.set()
        case .none:
            viewModel.selectedAnnotationID = nil
            preMoveItemState = nil
            selectDrag = nil
        }
    }

    /// The cursor says what a press does: a hand to move, resize arrows on corners, a
    /// crosshair on an arrow's ends. Other tools keep the arrow.
    private func updateCursor(at point: CGPoint, canvasScale: CGFloat) {
        guard viewModel.activeTool == .select else {
            NSCursor.arrow.set()
            return
        }
        let target = pointerTarget(at: point, canvasScale: canvasScale)
        #if DEBUG
        EditorDebugState.pointerTarget = target
        #endif
        CanvasCursor.cursor(for: target).set()
    }

    // MARK: Drawing

    @ViewBuilder
    private func renderAnnotationItem(_ item: AnnotationItem, canvasScale: CGFloat) -> some View {
        switch item.type {
        case .arrow(let start, let end):
            ZStack {
                arrowShaft(start: start, end: end, canvasScale: canvasScale)
                    .stroke(item.color.swiftUIColor, style: StrokeStyle(lineWidth: item.strokeWidth * canvasScale, lineCap: .round))
                arrowHead(start: start, end: end, strokeWidth: item.strokeWidth, canvasScale: canvasScale)
                    .fill(item.color.swiftUIColor)
            }

        case .rectangle(let rect, let isFilled):
            let norm = DisplayGeometry.normalizeRect(rect)
            Rectangle()
                .fill(isFilled ? item.color.swiftUIColor : Color.clear)
                .overlay(Rectangle().stroke(item.color.swiftUIColor, lineWidth: item.strokeWidth * canvasScale))
                .frame(width: norm.width * canvasScale, height: norm.height * canvasScale)
                .position(
                    x: (norm.origin.x + norm.width / 2) * canvasScale,
                    y: (norm.origin.y + norm.height / 2) * canvasScale
                )

        case .ellipse(let rect, let isFilled):
            let norm = DisplayGeometry.normalizeRect(rect)
            Ellipse()
                .fill(isFilled ? item.color.swiftUIColor : Color.clear)
                .overlay(Ellipse().stroke(item.color.swiftUIColor, lineWidth: item.strokeWidth * canvasScale))
                .frame(width: norm.width * canvasScale, height: norm.height * canvasScale)
                .position(
                    x: (norm.origin.x + norm.width / 2) * canvasScale,
                    y: (norm.origin.y + norm.height / 2) * canvasScale
                )

        case .text(_, let text, let fontSize):
            textBox(item, text: text, fontSize: fontSize, canvasScale: canvasScale)

        case .highlighter(let points):
            if points.count > 1 {
                Path { path in
                    path.move(to: CGPoint(x: points[0].x * canvasScale, y: points[0].y * canvasScale))
                    for p in points.dropFirst() {
                        path.addLine(to: CGPoint(x: p.x * canvasScale, y: p.y * canvasScale))
                    }
                }
                .stroke(item.color.swiftUIColor.opacity(0.4), style: StrokeStyle(lineWidth: item.strokeWidth * 2.5 * canvasScale, lineCap: .round, lineJoin: .round))
            }

        case .redaction, .line, .pen, .step, .blur, .pixelate:
            EmptyView()
        }
    }

    /// A text box drawn with the export's own text drawing (TextBoxLayout), scaled to the
    /// canvas, so line breaks and spacing match the copied or saved image.
    private func textBox(_ item: AnnotationItem, text: String, fontSize: CGFloat, canvasScale: CGFloat) -> some View {
        let frame = item.boundingBox
        let textRect = TextBoxLayout.textRect(in: frame, fontSize: fontSize, boxed: item.isBoxedText)
        let borderWidth = TextBoxLayout.borderWidth(fontSize: fontSize)
        return Canvas { context, _ in
            context.scaleBy(x: canvasScale, y: canvasScale)
            let box = CGRect(origin: .zero, size: frame.size)
            if let fill = item.textFill {
                context.fill(Path(box), with: .color(fill.swiftUIColor))
            }
            if item.textBorder {
                context.stroke(
                    Path(box.insetBy(dx: borderWidth / 2, dy: borderWidth / 2)),
                    with: .color(item.color.swiftUIColor),
                    lineWidth: borderWidth
                )
            }
            guard !text.isEmpty else { return }
            context.withCGContext { cgContext in
                NSGraphicsContext.saveGraphicsState()
                NSGraphicsContext.current = NSGraphicsContext(cgContext: cgContext, flipped: true)
                (text as NSString).draw(
                    with: textRect.offsetBy(dx: -frame.minX, dy: -frame.minY),
                    options: [.usesLineFragmentOrigin, .usesFontLeading],
                    attributes: TextBoxLayout.attributes(fontSize: fontSize, color: item.color.nsColor)
                )
                NSGraphicsContext.restoreGraphicsState()
            }
        }
        .frame(width: frame.width * canvasScale, height: frame.height * canvasScale)
        .position(
            x: (frame.origin.x + frame.width / 2) * canvasScale,
            y: (frame.origin.y + frame.height / 2) * canvasScale
        )
        .allowsHitTesting(false)
    }

    /// The selected mark: an outline that fits it and its handles. An arrow shows only its two
    /// ends, never a loose rectangle. Handles are drawn for the select tool, which uses them.
    @ViewBuilder
    private func selectionChrome(for item: AnnotationItem, canvasScale: CGFloat) -> some View {
        let showsHandles = viewModel.activeTool == .select
        ZStack(alignment: .topLeading) {
            if let frame = item.editFrame {
                Rectangle()
                    .stroke(Quiet.accent, lineWidth: 1)
                    .frame(width: frame.width * canvasScale, height: frame.height * canvasScale)
                    .position(x: frame.midX * canvasScale, y: frame.midY * canvasScale)
            }
            if showsHandles || item.editFrame == nil {
                ForEach(item.handlePositions, id: \.handle) { entry in
                    SelectionHandle(isRound: entry.handle.isArrowEnd)
                        .position(x: entry.point.x * canvasScale, y: entry.point.y * canvasScale)
                }
            }
        }
        .allowsHitTesting(false)
    }

    @ViewBuilder
    private func renderActiveDrawingShape(start: CGPoint, current: CGPoint, canvasScale: CGFloat) -> some View {
        let minX = min(start.x, current.x)
        let minY = min(start.y, current.y)
        let width = abs(current.x - start.x)
        let height = abs(current.y - start.y)

        switch viewModel.activeTool {
        case .arrow:
            ZStack {
                arrowShaft(start: start, end: current, canvasScale: canvasScale)
                    .stroke(viewModel.selectedColor.swiftUIColor, style: StrokeStyle(lineWidth: viewModel.selectedStrokeWidth * canvasScale, lineCap: .round))
                arrowHead(start: start, end: current, strokeWidth: viewModel.selectedStrokeWidth, canvasScale: canvasScale)
                    .fill(viewModel.selectedColor.swiftUIColor)
            }

        case .rectangle:
            Rectangle()
                .stroke(viewModel.selectedColor.swiftUIColor, lineWidth: viewModel.selectedStrokeWidth * canvasScale)
                .frame(width: width * canvasScale, height: height * canvasScale)
                .position(x: (minX + width / 2) * canvasScale, y: (minY + height / 2) * canvasScale)

        case .ellipse:
            Ellipse()
                .stroke(viewModel.selectedColor.swiftUIColor, lineWidth: viewModel.selectedStrokeWidth * canvasScale)
                .frame(width: width * canvasScale, height: height * canvasScale)
                .position(x: (minX + width / 2) * canvasScale, y: (minY + height / 2) * canvasScale)

        case .redaction:
            Rectangle()
                .fill(Color.gray.opacity(0.5))
                .overlay(Rectangle().stroke(Color.red, lineWidth: 1.5))
                .frame(width: width * canvasScale, height: height * canvasScale)
                .position(x: (minX + width / 2) * canvasScale, y: (minY + height / 2) * canvasScale)

        case .highlighter:
            if freehandPoints.count > 1 {
                Path { path in
                    path.move(to: CGPoint(x: freehandPoints[0].x * canvasScale, y: freehandPoints[0].y * canvasScale))
                    for p in freehandPoints.dropFirst() {
                        path.addLine(to: CGPoint(x: p.x * canvasScale, y: p.y * canvasScale))
                    }
                }
                .stroke(viewModel.selectedColor.swiftUIColor.opacity(0.4), style: StrokeStyle(lineWidth: viewModel.selectedStrokeWidth * 2.5 * canvasScale, lineCap: .round, lineJoin: .round))
            }

        default:
            EmptyView()
        }
    }

    private func arrowShaft(start: CGPoint, end: CGPoint, canvasScale: CGFloat) -> Path {
        Path { path in
            path.move(to: CGPoint(x: start.x * canvasScale, y: start.y * canvasScale))
            path.addLine(to: CGPoint(x: end.x * canvasScale, y: end.y * canvasScale))
        }
    }

    private func arrowHead(start: CGPoint, end: CGPoint, strokeWidth: CGFloat, canvasScale: CGFloat) -> Path {
        let tip = CGPoint(x: end.x * canvasScale, y: end.y * canvasScale)
        let tail = CGPoint(x: start.x * canvasScale, y: start.y * canvasScale)
        let angle = atan2(tip.y - tail.y, tip.x - tail.x)
        let headLength = max(strokeWidth * 4, 14) * canvasScale
        let headAngle = CGFloat.pi / 6
        let left = CGPoint(
            x: tip.x - headLength * cos(angle - headAngle),
            y: tip.y - headLength * sin(angle - headAngle)
        )
        let right = CGPoint(
            x: tip.x - headLength * cos(angle + headAngle),
            y: tip.y - headLength * sin(angle + headAngle)
        )

        return Path { path in
            path.move(to: tip)
            path.addLine(to: left)
            path.addLine(to: right)
            path.closeSubpath()
        }
    }
}

/// A grab point on the selected mark: white with an accent ring, so it reads on any picture.
/// Square on a box's corners, round on an arrow's ends.
private struct SelectionHandle: View {
    let isRound: Bool
    private let size: CGFloat = 10

    var body: some View {
        Group {
            if isRound {
                Circle().fill(Color.white).overlay(Circle().strokeBorder(Quiet.accent, lineWidth: 1.5))
            } else {
                RoundedRectangle(cornerRadius: 2, style: .continuous)
                    .fill(Color.white)
                    .overlay(RoundedRectangle(cornerRadius: 2, style: .continuous).strokeBorder(Quiet.accent, lineWidth: 1.5))
            }
        }
        .frame(width: size, height: size)
        .shadow(color: .black.opacity(0.25), radius: 1, x: 0, y: 0.5)
    }
}

/// The select tool's cursors: what a press will do where the pointer is.
@MainActor
enum CanvasCursor {
    static func cursor(for target: CanvasPointerTarget) -> NSCursor {
        switch target {
        case .none:
            return .arrow
        case .body:
            return .openHand
        case .handle(_, let handle):
            return resize(handle)
        }
    }

    private static func resize(_ handle: AnnotationHandle) -> NSCursor {
        if handle.isArrowEnd { return .crosshair }
        if #available(macOS 15.0, *) {
            let position: NSCursor.FrameResizePosition
            switch handle {
            case .topLeft: position = .topLeft
            case .topRight: position = .topRight
            case .bottomLeft: position = .bottomLeft
            default: position = .bottomRight
            }
            return NSCursor.frameResize(position: position, directions: .all)
        }
        // macOS 14 has no diagonal resize cursor: draw one from a symbol.
        let falling = handle == .topLeft || handle == .bottomRight
        return falling ? diagonalFalling : diagonalRising
    }

    private static let diagonalFalling = symbolCursor("arrow.up.left.and.arrow.down.right")
    private static let diagonalRising = symbolCursor("arrow.up.right.and.arrow.down.left")

    /// A black symbol on a white outline, so it shows on light and dark pictures.
    private static func symbolCursor(_ name: String) -> NSCursor {
        let configuration = NSImage.SymbolConfiguration(pointSize: 13, weight: .bold)
        guard let symbol = NSImage(systemSymbolName: name, accessibilityDescription: nil)?
            .withSymbolConfiguration(configuration) else { return .crosshair }
        let size = NSSize(width: 20, height: 20)
        let image = NSImage(size: size, flipped: false) { rect in
            let glyph = NSRect(
                x: (rect.width - symbol.size.width) / 2, y: (rect.height - symbol.size.height) / 2,
                width: symbol.size.width, height: symbol.size.height
            )
            for (dx, dy) in [(-1.0, 0.0), (1, 0), (0, -1), (0, 1), (-1, -1), (1, 1), (-1, 1), (1, -1)] {
                tinted(symbol, .white).draw(in: glyph.offsetBy(dx: dx, dy: dy))
            }
            tinted(symbol, .black).draw(in: glyph)
            return true
        }
        return NSCursor(image: image, hotSpot: NSPoint(x: size.width / 2, y: size.height / 2))
    }

    private static func tinted(_ image: NSImage, _ colour: NSColor) -> NSImage {
        NSImage(size: image.size, flipped: false) { rect in
            image.draw(in: rect)
            colour.set()
            rect.fill(using: .sourceAtop)
            return true
        }
    }
}
