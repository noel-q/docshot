import SwiftUI
import AppKit

public struct CanvasView: View {
    @ObservedObject var viewModel: EditorViewModel

    /// A press is being held; the view model knows what it does.
    @State private var isPressing = false
    /// The press only started or ended typing; the rest of its drag draws nothing.
    @State private var isIgnoringPress = false
    @FocusState private var isTextFieldFocused: Bool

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

                    // Every mark, drawn as the export draws it.
                    marksLayer(canvasScale: canvasScale)

                    // The selected mark's outline and handles, above every mark.
                    if let selected = viewModel.selectedAnnotation, selected.id != viewModel.editingTextID {
                        selectionChrome(for: selected, canvasScale: canvasScale)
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
                        .font(Font(TextBoxLayout.font(size: fontSize * canvasScale, face: item.textFace) as CTFont))
                        .foregroundColor(item.color.swiftUIColor)
                        .padding(padding)
                        .background(item.textFill?.swiftUIColor ?? Color.white.opacity(0.9))
                        .overlay {
                            if let border = item.style.textBorderColour {
                                Rectangle().strokeBorder(
                                    border.swiftUIColor,
                                    lineWidth: TextBoxLayout.borderWidth(fontSize: fontSize) * canvasScale
                                )
                            }
                        }
                        .frame(width: max(frame.width * canvasScale, 100), height: max(frame.height * canvasScale, 30))
                        .rotationEffect(.radians(Double(item.rotation)))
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
                    if let crop = viewModel.cropDraft ?? viewModel.cropRect {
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
                        guard viewModel.editingTextID == nil, !isPressing else { return }
                        updateCursor(at: CGPoint(x: location.x / canvasScale, y: location.y / canvasScale), canvasScale: canvasScale)
                    case .ended:
                        if !isPressing { NSCursor.arrow.set() }
                    }
                }
                .gesture(
                    DragGesture(minimumDistance: 0)
                        .onChanged { value in
                            guard !isIgnoringPress else { return }
                            if viewModel.editingTextID != nil {
                                // A press beside the text ends the typing and keeps the text.
                                isIgnoringPress = true
                                viewModel.commitTextEditing()
                                return
                            }
                            let point = CGPoint(x: value.location.x / canvasScale, y: value.location.y / canvasScale)
                            guard isPressing else {
                                let start = CGPoint(x: value.startLocation.x / canvasScale, y: value.startLocation.y / canvasScale)
                                press(at: start, canvasScale: canvasScale)
                                return
                            }
                            viewModel.pointerDragged(to: point, modifiers: Self.heldModifiers)
                        }
                        .onEnded { value in
                            isIgnoringPress = false
                            guard isPressing else { return }
                            isPressing = false
                            let point = CGPoint(x: value.location.x / canvasScale, y: value.location.y / canvasScale)
                            viewModel.pointerReleased(at: point, modifiers: Self.heldModifiers, unit: unit(canvasScale))
                            updateCursor(at: point, canvasScale: canvasScale)
                        }
                )
            }
            .frame(width: geometry.size.width, height: geometry.size.height)
        }
    }

    // MARK: Pointer

    /// Image pixels per screen point.
    private func unit(_ canvasScale: CGFloat) -> CGFloat { 1 / max(canvasScale, 0.01) }

    private static var heldModifiers: CaptureModifiers {
        var held: CaptureModifiers = []
        if NSEvent.modifierFlags.contains(.shift) { held.insert(.shift) }
        if NSEvent.modifierFlags.contains(.command) { held.insert(.command) }
        return held
    }

    private func press(at point: CGPoint, canvasScale: CGFloat) {
        // Clicking the canvas takes focus back from the export size fields, so the tool keys
        // work again.
        if let window = NSApp.keyWindow, window.firstResponder is NSText {
            window.makeFirstResponder(nil)
        }
        let pixels = unit(canvasScale)
        let target = viewModel.pointerTarget(at: point, unit: pixels)
        #if DEBUG
        EditorDebugState.lastPress = (point, target)
        #endif
        // SwiftUI's drag does not say how many clicks began it.
        if NSApp.currentEvent?.clickCount == 2, viewModel.editText(at: point, unit: pixels) {
            isIgnoringPress = true
            return
        }
        isPressing = true
        viewModel.pointerPressed(at: point, modifiers: Self.heldModifiers, unit: pixels)
        switch target {
        case .body, .handle(_, .turn): NSCursor.closedHand.set()
        default: break
        }
    }

    /// The cursor says what a press does: a hand to move or turn, resize arrows on corners, a
    /// crosshair on an arrow's ends and where a press draws.
    private func updateCursor(at point: CGPoint, canvasScale: CGFloat) {
        let target = viewModel.pointerTarget(at: point, unit: unit(canvasScale))
        #if DEBUG
        EditorDebugState.pointerTarget = target
        #endif
        CanvasCursor.cursor(
            for: target, tool: viewModel.activeTool, rotation: viewModel.selectedAnnotation?.rotation ?? 0
        ).set()
    }

    // MARK: Drawing

    /// The marks and the one being drawn, with the export's own drawing (MarkRenderer) scaled to
    /// the canvas, so what is seen is what is copied or saved.
    private func marksLayer(canvasScale: CGFloat) -> some View {
        var marks = viewModel.annotations
        if let draft = viewModel.draft { marks.append(draft) }
        let shown = marks
        let typing = viewModel.editingTextID
        let picture = MarkPicture(viewModel.baseImage)
        return Canvas { context, _ in
            context.withCGContext { cgContext in
                cgContext.scaleBy(x: canvasScale, y: canvasScale)
                MarkRenderer.draw(shown, hiding: typing, in: cgContext, picture: picture)
            }
        }
        .allowsHitTesting(false)
    }

    /// The selected mark: an outline that fits it, turned with it, and its handles. An arrow
    /// shows only its two ends, never a loose rectangle. A freehand stroke shows its handles for
    /// the select tool alone, because the tool that drew it never holds it.
    @ViewBuilder
    private func selectionChrome(for item: AnnotationItem, canvasScale: CGFloat) -> some View {
        let showsHandles = viewModel.activeTool == .select || !item.isFreehand
        let handles = showsHandles ? item.handlePositions(unit: unit(canvasScale)) : []
        let corners = item.corners.map { CGPoint(x: $0.x * canvasScale, y: $0.y * canvasScale) }
        ZStack(alignment: .topLeading) {
            if item.editFrame != nil {
                Path { path in
                    path.addLines(corners)
                    path.closeSubpath()
                    if let turn = handles.first(where: { $0.handle == .turn })?.point {
                        let end = CGPoint(x: turn.x * canvasScale, y: turn.y * canvasScale)
                        path.move(to: Self.nearerSide(of: corners, to: end))
                        path.addLine(to: end)
                    }
                }
                .stroke(Quiet.accent, lineWidth: 1)
            }
            ForEach(handles, id: \.handle) { entry in
                SelectionHandle(isRound: entry.handle.isArrowEnd || entry.handle == .turn)
                    .position(x: entry.point.x * canvasScale, y: entry.point.y * canvasScale)
            }
        }
        .allowsHitTesting(false)
    }

    /// The middle of the top or bottom side, whichever the turning handle stands beside: it
    /// moves below a mark at the top of the picture.
    static func nearerSide(of corners: [CGPoint], to point: CGPoint) -> CGPoint {
        func middle(_ a: CGPoint, _ b: CGPoint) -> CGPoint { CGPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2) }
        let top = middle(corners[0], corners[1]), bottom = middle(corners[2], corners[3])
        return CaptureGeometry.distance(top, point) < CaptureGeometry.distance(bottom, point) ? top : bottom
    }
}

/// A grab point on the selected mark: white with an accent ring, so it reads on any picture.
/// Square on a box's corners, round on an arrow's ends and where it turns.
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

/// What a press will do where the pointer is, in the editor and on the capture screen.
@MainActor
enum CanvasCursor {
    static func cursor(for target: CanvasPointerTarget, tool: AnnotationTool, rotation: CGFloat) -> NSCursor {
        switch target {
        case .none:
            switch tool {
            case .select: return .arrow
            case .text: return .iBeam
            default: return .crosshair
            }
        case .body, .handle(_, .turn):
            return .openHand
        case .handle(_, let handle):
            return resize(handle, rotation: rotation)
        }
    }

    /// A turned box's corners point other ways, so the arrow turns with them.
    private static func resize(_ handle: AnnotationHandle, rotation: CGFloat) -> NSCursor {
        let direction: Int
        switch handle {
        case .topRight: direction = 1
        case .bottomRight: direction = 3
        case .bottomLeft: direction = 5
        case .topLeft: direction = 7
        case .arrowStart, .arrowEnd, .turn: return .crosshair
        }
        return resize(direction: direction + Int((rotation / (.pi / 4)).rounded()))
    }

    /// The resize arrow for one of eight directions, clockwise from straight up.
    static func resize(direction: Int) -> NSCursor {
        let eighth = ((direction % 8) + 8) % 8
        if #available(macOS 15.0, *) {
            let positions: [NSCursor.FrameResizePosition] = [
                .top, .topRight, .right, .bottomRight, .bottom, .bottomLeft, .left, .topLeft,
            ]
            return NSCursor.frameResize(position: positions[eighth], directions: .all)
        }
        // macOS 14 has no diagonal resize cursor: draw one from a symbol.
        switch eighth % 4 {
        case 0: return .resizeUpDown
        case 1: return diagonalRising
        case 2: return .resizeLeftRight
        default: return diagonalFalling
        }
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
