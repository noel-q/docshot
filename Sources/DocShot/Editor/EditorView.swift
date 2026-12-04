import SwiftUI
import AppKit

public struct EditorView: View {
    /// Redraws this view when the colour theme changes (C0.7).
    @ObservedObject private var themeController = ThemeController.shared
    @ObservedObject var viewModel: EditorViewModel
    public var onClose: () -> Void
    
    @State private var errorMessage: String?
    @State private var showErrorAlert: Bool = false
    @State private var isExporting: Bool = false
    @State private var outputStatus: String?
    @State private var exportIssue: String?
    @State private var keyMonitor: Any?
    /// Escape on the discard prompt; removed when the prompt ends or the editor goes away.
    @State private var discardEscapeMonitor: Any?
    
    public init(viewModel: EditorViewModel, onClose: @escaping () -> Void) {
        self.viewModel = viewModel
        self.onClose = onClose
    }
    
    public var body: some View {
        VStack(spacing: 0) {
            toolbar
            QuietRule()
            if showsTextOptions {
                TextOptionsBar(viewModel: viewModel)
                QuietRule()
            }
            // The image sits on the canvas, the bars on surface (image editor in Quiet).
            CanvasView(viewModel: viewModel)
                .padding(Quiet.Space.s6)
                .background(Quiet.canvas)
            QuietRule()
            actionBar
        }
        .frame(minWidth: 700, minHeight: 500)
        // Behind the see-through rules, so they blend as `line` should.
        .background(Quiet.surface)
        .onAppear { installKeyMonitor() }
        .onDisappear { removeKeyMonitor() }
        .alert(isPresented: $showErrorAlert) {
            Alert(
                title: Text("Could not export"),
                message: Text(errorMessage ?? "Something went wrong while exporting the image."),
                dismissButton: .default(Text("OK"))
            )
        }
    }

    // MARK: Toolbar

    /// Tools, colours, widths, then undo, redo and delete. Selection is neutral: `selection`
    /// behind, `ink` in front; the accent stays for Copy.
    private var toolbar: some View {
        HStack(spacing: Quiet.Space.s3) {
            AnnotationStyleBar(
                activeTool: $viewModel.activeTool,
                // Picking a colour also recolours the selected mark.
                color: Binding(get: { viewModel.selectedColor }, set: { viewModel.pickColour($0) }),
                width: $viewModel.selectedStrokeWidth,
                showsToolKeys: true
            )

            Spacer(minLength: 0)

            HStack(spacing: Quiet.Space.s1) {
                EditorIconButton("pip.enter", help: "Float on screen (⌘F)", disabled: isExporting) { performFloat() }
                    .keyboardShortcut("f", modifiers: [.command])
                QuietRule(vertical: true)
                EditorIconButton("arrow.uturn.backward", help: "Undo (⌘Z)", disabled: !viewModel.canUndo) { viewModel.undo() }
                    .keyboardShortcut("z", modifiers: [.command])
                EditorIconButton("arrow.uturn.forward", help: "Redo (⇧⌘Z)", disabled: !viewModel.canRedo) { viewModel.redo() }
                    .keyboardShortcut("z", modifiers: [.command, .shift])
                EditorIconButton("trash", help: "Delete the selected mark (⌫)", disabled: viewModel.selectedAnnotationID == nil) {
                    viewModel.deleteSelectedAnnotation()
                }
                .keyboardShortcut(.delete, modifiers: [])
            }
        }
        .padding(.horizontal, Quiet.Space.s4)
        .padding(.vertical, Quiet.Space.s2)
        .background(Quiet.surface)
    }

    /// Text options appear only while they apply: the text tool, or a text box selected with
    /// the select tool.
    private var showsTextOptions: Bool {
        viewModel.activeTool == .text || viewModel.styledTextAnnotation != nil
    }

    // MARK: Action bar

    /// Discard and the size on the left; the result, Save and the one accent button, Copy, on
    /// the right, each with its key.
    private var actionBar: some View {
        HStack(spacing: Quiet.Space.s3) {
            Button(action: requestDiscard) {
                HStack(spacing: Quiet.Space.s1) {
                    KeyHint(keys: "esc")
                    Text("Discard").font(Quiet.Font.ui).foregroundStyle(Quiet.inkMuted)
                }
            }
            .buttonStyle(.plain)
            .disabled(isExporting)
            .keyboardShortcut(.escape, modifiers: [])
            .help("Discard the screenshot (esc)")
            .accessibilityLabel("Discard")

            ExportSizeControl(viewModel: viewModel)

            Spacer(minLength: Quiet.Space.s2)

            if isExporting {
                ProgressView()
                    .controlSize(.small)
            } else if let issue = exportIssue ?? viewModel.exportSizeErrorMessage {
                Label(issue, systemImage: "exclamationmark.triangle")
                    .font(Quiet.Font.caption)
                    .foregroundStyle(Quiet.danger)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
            } else if let outputStatus {
                Label(outputStatus, systemImage: "checkmark")
                    .font(Quiet.Font.caption)
                    .foregroundStyle(Quiet.inkMuted)
                    .lineLimit(1)
            }

            Button(action: performSave) {
                Text("Save…  ⌘S")
            }
            .controlSize(.large)
            .disabled(isExporting)
            .keyboardShortcut("s", modifiers: [.command])
            .help("Save a PNG (⌘S)")
            .accessibilityLabel("Save")

            Button {
                performCopy()
            } label: {
                AccentButtonLabel("Copy  ↵")
            }
            .buttonStyle(.borderedProminent)
            .tint(Quiet.accent)
            .controlSize(.large)
            .disabled(isExporting)
            .keyboardShortcut("c", modifiers: [.command])
            .help("Copy the PNG (⌘C). Return copies and closes.")
            .accessibilityLabel("Copy")
        }
        .padding(.horizontal, Quiet.Space.s4)
        .padding(.vertical, Quiet.Space.s3)
        .background(Quiet.surface)
    }

    /// Renders the export, or reports why it could not be produced. An invalid export size is
    /// reported inline next to the size control; only a genuine render failure raises an alert.
    private func renderExport() async -> Data? {
        let result = await ExportService.shared.exportPNGResult(
            baseImage: viewModel.baseImage,
            annotations: viewModel.annotations,
            cropRect: viewModel.cropRect,
            exportSize: viewModel.exportSize
        )

        switch result {
        case .success(let data):
            return data
        case .failure(.sizing(let sizingError)):
            self.exportIssue = sizingError.errorDescription
            return nil
        case .failure(.renderFailed):
            self.errorMessage = ExportError.renderFailed.errorDescription
            self.showErrorAlert = true
            return nil
        }
    }

    /// Tool keys and Return act only while the canvas has focus: the editor window is key,
    /// nothing is presented over it, and no text field is being edited.
    private func installKeyMonitor() {
        removeKeyMonitor()
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown]) { event in
            guard let window = EditorWindowController.shared.currentWindow,
                  event.window === window,
                  window.attachedSheet == nil,
                  !isExporting else {
                return event
            }

            let command = EditorKeyCommand.resolve(
                characters: event.charactersIgnoringModifiers,
                keyCode: event.keyCode,
                hasCommandModifiers: !event.modifierFlags.intersection([.command, .option, .control]).isEmpty,
                isEditingText: window.firstResponder is NSText
            )

            switch command {
            case .selectTool(let tool):
                viewModel.activeTool = tool
                return nil
            case .copyAndClose:
                performCopy(closeOnSuccess: true)
                return nil
            case nil:
                return event
            }
        }
    }

    private func removeKeyMonitor() {
        if let keyMonitor {
            NSEvent.removeMonitor(keyMonitor)
        }
        keyMonitor = nil
        // The editor can close under the discard prompt (a new capture replaces it).
        removeDiscardEscapeMonitor()
    }

    private func removeDiscardEscapeMonitor() {
        if let discardEscapeMonitor {
            NSEvent.removeMonitor(discardEscapeMonitor)
        }
        discardEscapeMonitor = nil
    }

    /// Discard and Escape. While typing, Escape first ends the typing and keeps the text. With
    /// no marks the editor closes at once; with marks it asks first, because the marks are
    /// lost when Captures is not keeping this screenshot. Keep editing is the default, and
    /// Escape on the prompt also returns to the editor.
    private func requestDiscard() {
        if viewModel.editingTextID != nil {
            viewModel.commitTextEditing()
            EditorWindowController.shared.currentWindow?.makeFirstResponder(nil)
            return
        }
        guard viewModel.hasMarks, let window = EditorWindowController.shared.currentWindow else {
            onClose()
            return
        }
        guard window.attachedSheet == nil else { return }

        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = "Discard your marks?"
        alert.informativeText = viewModel.captureID != nil || ClipboardHistoryController.shared.keepsCaptures
            ? "The screenshot and its marks stay in Captures."
            : "Captures isn’t keeping this screenshot, so the marks can’t be brought back."
        alert.addButton(withTitle: "Keep editing")
        alert.addButton(withTitle: "Discard")

        removeDiscardEscapeMonitor()
        discardEscapeMonitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown]) { event in
            guard event.keyCode == EditorKeyCommand.escapeKeyCode, event.window === alert.window else { return event }
            window.endSheet(alert.window, returnCode: .alertFirstButtonReturn)
            return nil
        }
        alert.beginSheetModal(for: window) { response in
            removeDiscardEscapeMonitor()
            if response == .alertSecondButtonReturn {
                onClose()
            }
        }
        #if DEBUG
        EditorDebugState.discardPrompt = alert
        #endif
    }

    private func performCopy(closeOnSuccess: Bool = false) {
        guard !isExporting else { return }
        isExporting = true
        outputStatus = nil
        exportIssue = nil

        Task {
            let pngData = await renderExport()
            self.isExporting = false

            guard let data = pngData else { return }

            if OutputService.shared.copyToClipboard(pngData: data) {
                if closeOnSuccess {
                    // Return is the one-key exit: the copy has landed, so close.
                    self.onClose()
                    return
                }
                // Cmd+C and the button keep the editor open (Discard is the explicit exit path)
                self.outputStatus = "Copied to clipboard"
            } else {
                self.errorMessage = "Failed to copy screenshot to the clipboard."
                self.showErrorAlert = true
            }
        }
    }

    /// Float (C4b): the image with its marks, in its own window above the others. The editor
    /// stays open; nothing is written to disk.
    private func performFloat() {
        guard !isExporting else { return }
        Task {
            let result = await ExportService.shared.exportPNGResult(
                baseImage: viewModel.baseImage, annotations: viewModel.annotations,
                cropRect: viewModel.cropRect, exportSize: .native
            )
            guard case .success(let png) = result, let image = FloatController.image(fromPNG: png) else {
                NSSound.beep()
                return
            }
            FloatController.shared.float(image)
        }
    }

    private func performSave() {
        guard !isExporting else { return }
        isExporting = true
        outputStatus = nil
        exportIssue = nil

        let parentWin = EditorWindowController.shared.currentWindow

        Task {
            let pngData = await renderExport()
            self.isExporting = false

            guard let data = pngData else { return }

            let result = await OutputService.shared.saveWithPanel(pngData: data, parentWindow: parentWin)
            switch result {
            case .saved(let url):
                // Show success status and retain editor window open (Discard is explicit exit path)
                self.outputStatus = "Saved \(url.lastPathComponent)"
            case .cancelled:
                break
            case .failed(let msg):
                self.errorMessage = msg
                self.showErrorAlert = true
            }
        }
    }
}

/// An icon button in an editor bar: `ink-muted`, `ink-faint` when it cannot act.
struct EditorIconButton: View {
    let symbol: String
    let help: String
    let disabled: Bool
    let action: () -> Void

    init(_ symbol: String, help: String, disabled: Bool = false, action: @escaping () -> Void) {
        self.symbol = symbol
        self.help = help
        self.disabled = disabled
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(Quiet.Font.ui)
                .foregroundStyle(disabled ? Quiet.inkFaint : Quiet.inkMuted)
                .frame(width: Quiet.Space.s8, height: Quiet.Space.s8)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(disabled)
        .help(help)
        .accessibilityLabel(help)
    }
}

/// The annotation tools, colours and line widths, shared by the image and video editors.
/// Selection is neutral: `selection` behind, `ink` in front, an `ink` ring round the colour.
/// The annotation colours are the picture's colours, not the interface's.
struct AnnotationStyleBar: View {
    @Binding var activeTool: AnnotationTool
    @Binding var color: CodableColor
    @Binding var width: CGFloat
    /// The image editor has a key for each tool; the video editor does not.
    var showsToolKeys: Bool

    static let colours: [CodableColor] = [.red, .green, .blue, .yellow, .orange, .white, .black]
    static let widths: [CGFloat] = [2.0, 4.0, 6.0, 8.0]

    var body: some View {
        HStack(spacing: Quiet.Space.s3) {
            HStack(spacing: Quiet.Space.s1) {
                ForEach(AnnotationTool.allCases) { tool in
                    let isActive = activeTool == tool
                    let name = showsToolKeys ? tool.tooltip : tool.rawValue
                    Button {
                        activeTool = tool
                    } label: {
                        Image(systemName: tool.systemImage)
                            .font(Quiet.Font.ui)
                            .foregroundStyle(isActive ? Quiet.ink : Quiet.inkMuted)
                            .frame(width: Quiet.Space.s8, height: Quiet.Space.s8)
                            .background(
                                RoundedRectangle(cornerRadius: Quiet.Radius.sm, style: .continuous)
                                    .fill(isActive ? Quiet.selection : Color.clear)
                            )
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help(name)
                    .accessibilityLabel(name)
                    .accessibilityAddTraits(isActive ? .isSelected : [])
                }
            }

            QuietRule(vertical: true)

            HStack(spacing: Quiet.Space.s2) {
                ForEach(Self.colours.indices, id: \.self) { index in
                    let colour = Self.colours[index]
                    let isSelected = color == colour
                    Button {
                        color = colour
                    } label: {
                        Circle()
                            .fill(colour.swiftUIColor)
                            .frame(width: Quiet.Space.s4, height: Quiet.Space.s4)
                            .overlay(Circle().strokeBorder(Quiet.line, lineWidth: 1))
                            .padding(Quiet.Space.s1)
                            .overlay(Circle().strokeBorder(isSelected ? Quiet.ink : Color.clear, lineWidth: 2))
                            .contentShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .help(Self.colourName(colour))
                    .accessibilityLabel(Self.colourName(colour))
                    .accessibilityAddTraits(isSelected ? .isSelected : [])
                }
            }

            QuietRule(vertical: true)

            HStack(spacing: Quiet.Space.s1) {
                ForEach(Self.widths, id: \.self) { lineWidth in
                    let isSelected = width == lineWidth
                    Button {
                        width = lineWidth
                    } label: {
                        Circle()
                            .fill(Quiet.ink)
                            .frame(width: lineWidth * 1.5 + 4, height: lineWidth * 1.5 + 4)
                            .frame(width: Quiet.Space.s6, height: Quiet.Space.s6)
                            .background(
                                RoundedRectangle(cornerRadius: Quiet.Radius.sm, style: .continuous)
                                    .fill(isSelected ? Quiet.selection : Color.clear)
                            )
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help("Line width \(Int(lineWidth))")
                    .accessibilityLabel("Line width \(Int(lineWidth))")
                    .accessibilityAddTraits(isSelected ? .isSelected : [])
                }
            }
        }
    }

    static func colourName(_ colour: CodableColor) -> String {
        switch colour {
        case .red: return "Red"
        case .green: return "Green"
        case .blue: return "Blue"
        case .yellow: return "Yellow"
        case .orange: return "Orange"
        case .white: return "White"
        case .black: return "Black"
        default: return "Colour"
        }
    }
}

/// Text size, fill and border, shown under the toolbar while the text tool is active or a
/// text box is selected with the select tool. It edits that text box, or the one being typed
/// into (one undo step each), and sets the options for the next one. The text colour is the
/// toolbar's colour.
struct TextOptionsBar: View {
    @ObservedObject var viewModel: EditorViewModel

    var body: some View {
        let shown = viewModel.shownTextOptions
        HStack(spacing: Quiet.Space.s3) {
            HStack(spacing: Quiet.Space.s1) {
                caption("Size")
                ForEach(Array(TextBoxLayout.fontSizes.enumerated()), id: \.offset) { index, size in
                    let isSelected = shown.fontSize == size
                    Button {
                        viewModel.setTextFontSize(size)
                    } label: {
                        Text("A")
                            .font(.system(size: 12 + CGFloat(index) * 2, weight: .semibold))
                            .foregroundStyle(isSelected ? Quiet.ink : Quiet.inkMuted)
                            .frame(width: Quiet.Space.s6, height: Quiet.Space.s6)
                            .background(
                                RoundedRectangle(cornerRadius: Quiet.Radius.sm, style: .continuous)
                                    .fill(isSelected ? Quiet.selection : Color.clear)
                            )
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help("Text size \(Int(size))")
                    .accessibilityLabel("Text size \(Int(size))")
                    .accessibilityAddTraits(isSelected ? .isSelected : [])
                }
            }

            QuietRule(vertical: true)

            HStack(spacing: Quiet.Space.s2) {
                caption("Fill")
                fillSwatch(nil, isSelected: shown.fill == nil)
                ForEach(AnnotationStyleBar.colours.indices, id: \.self) { index in
                    let colour = AnnotationStyleBar.colours[index]
                    fillSwatch(colour, isSelected: shown.fill == colour)
                }
            }

            QuietRule(vertical: true)

            Button {
                viewModel.setTextBorder(!shown.border)
            } label: {
                HStack(spacing: Quiet.Space.s1) {
                    Image(systemName: "square")
                        .font(Quiet.Font.ui)
                    Text("Border")
                        .font(Quiet.Font.ui)
                }
                .foregroundStyle(shown.border ? Quiet.ink : Quiet.inkMuted)
                .padding(.horizontal, Quiet.Space.s2)
                .frame(height: Quiet.Space.s6)
                .background(
                    RoundedRectangle(cornerRadius: Quiet.Radius.sm, style: .continuous)
                        .fill(shown.border ? Quiet.selection : Color.clear)
                )
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(shown.border ? "Remove the border" : "Add a border in the text colour")
            .accessibilityLabel("Border")
            .accessibilityAddTraits(shown.border ? .isSelected : [])

            Spacer(minLength: 0)
        }
        .padding(.horizontal, Quiet.Space.s4)
        .padding(.vertical, Quiet.Space.s2)
        .background(Quiet.surface)
    }

    private func caption(_ text: String) -> some View {
        Text(text)
            .font(Quiet.Font.caption)
            .foregroundStyle(Quiet.inkMuted)
            .padding(.trailing, Quiet.Space.s1)
    }

    /// A fill colour, or none: an empty circle with a slash.
    private func fillSwatch(_ colour: CodableColor?, isSelected: Bool) -> some View {
        let name = colour.map { "Fill: \(AnnotationStyleBar.colourName($0))" } ?? "No fill"
        return Button {
            viewModel.setTextFill(colour)
        } label: {
            ZStack {
                if let colour {
                    Circle().fill(colour.swiftUIColor)
                } else {
                    Path { path in
                        path.move(to: CGPoint(x: Quiet.Space.s4 * 0.85, y: Quiet.Space.s4 * 0.15))
                        path.addLine(to: CGPoint(x: Quiet.Space.s4 * 0.15, y: Quiet.Space.s4 * 0.85))
                    }
                    .stroke(Quiet.inkMuted, lineWidth: 1.5)
                }
            }
            .frame(width: Quiet.Space.s4, height: Quiet.Space.s4)
            .overlay(Circle().strokeBorder(colour == nil ? Quiet.inkMuted : Quiet.line, lineWidth: 1))
            .padding(Quiet.Space.s1)
            .overlay(Circle().strokeBorder(isSelected ? Quiet.ink : Color.clear, lineWidth: 2))
            .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .help(name)
        .accessibilityLabel(name)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

#if DEBUG
/// Debug builds only: what the editor's debug hooks read back.
@MainActor
enum EditorDebugState {
    /// The image on the canvas, in the editor window's content (top-left origin).
    static var canvasFrame: CGRect = .zero
    static var canvasScale: CGFloat = 1
    static var pointerTarget: CanvasPointerTarget = .none
    static var lastPress: (point: CGPoint, target: CanvasPointerTarget)?
    static weak var discardPrompt: NSAlert?
}

/// Debug builds only, reached through ClipboardDebugHooks (`editor-…` commands), and only on
/// a scratch store (`DOCSHOT_DEBUG_STORE`). Opens the editor on a made-up picture and drives
/// it with real key and mouse events, so the build-6 editor changes can be checked without a
/// person. Points are in image pixels.
///
/// `editor-sample`, `editor-empty`, `editor-key:<code>`, `editor-type:<text>`,
/// `editor-click:x,y`, `editor-drag:x1,y1,x2,y2`, `editor-hover:x,y`, `editor-tool:<key>`,
/// `editor-colour:<index>`, `editor-select:<index|none>`, `editor-text-size:<points>`,
/// `editor-text-fill:<index|none>`, `editor-text-border:<0|1>`, `editor-undo`,
/// `editor-export:<path>`, `editor-state`.
@MainActor
enum EditorDebugHooks {
    static func run(_ command: String, report: @escaping @MainActor (String) -> Void) {
        guard !(ProcessInfo.processInfo.environment["DOCSHOT_DEBUG_STORE"] ?? "").isEmpty else {
            return report("refused: \(command) needs DOCSHOT_DEBUG_STORE")
        }
        let controller = EditorWindowController.shared
        let parts = command.split(separator: ":", maxSplits: 1).map(String.init)
        let name = parts.first ?? command
        let argument = parts.count > 1 ? parts[1] : ""
        let numbers = argument.split(separator: ",").compactMap { Double($0) }.map { CGFloat($0) }

        if name == "editor-sample" || name == "editor-empty" {
            guard let image = samplePicture() else { return report("\(name): no picture") }
            controller.presentEditor(with: image, state: name == "editor-sample" ? sampleState() : nil)
            return after(0.6) { report(state(name)) }
        }
        guard let window = controller.currentWindow, let viewModel = controller.debugViewModel else {
            return report("\(name): no editor open")
        }

        switch name {
        case "editor-key":
            guard let code = numbers.first.map({ UInt16($0) }) else { return report("bad key") }
            let characters = code == EditorKeyCommand.escapeKeyCode ? "\u{1b}" : (code == 36 ? "\r" : "")
            postKey(code, characters: characters, to: NSApp.keyWindow ?? window)
        case "editor-type":
            for character in argument {
                postKey(0, characters: String(character), to: NSApp.keyWindow ?? window)
            }
        case "editor-click" where numbers.count == 2:
            postDrag(from: CGPoint(x: numbers[0], y: numbers[1]), to: CGPoint(x: numbers[0], y: numbers[1]), in: window, steps: 0)
        case "editor-drag" where numbers.count == 4:
            postDrag(from: CGPoint(x: numbers[0], y: numbers[1]), to: CGPoint(x: numbers[2], y: numbers[3]), in: window, steps: 8)
        case "editor-hover" where numbers.count == 2:
            EditorDebugState.pointerTarget = CanvasPointerTarget.resolve(
                at: CGPoint(x: numbers[0], y: numbers[1]), annotations: viewModel.annotations,
                selectedID: viewModel.selectedAnnotationID, tolerance: 8 / max(EditorDebugState.canvasScale, 0.01)
            )
        case "editor-tool":
            if let tool = AnnotationTool.tool(forKey: argument) { viewModel.activeTool = tool }
        case "editor-colour":
            if let index = Int(argument), AnnotationStyleBar.colours.indices.contains(index) {
                viewModel.pickColour(AnnotationStyleBar.colours[index])
            }
        case "editor-select":
            if let index = Int(argument), viewModel.annotations.indices.contains(index) {
                viewModel.selectedAnnotationID = viewModel.annotations[index].id
            } else {
                viewModel.selectedAnnotationID = nil
            }
        case "editor-text-size":
            if let size = numbers.first { viewModel.setTextFontSize(size) }
        case "editor-text-fill":
            if let index = Int(argument), AnnotationStyleBar.colours.indices.contains(index) {
                viewModel.setTextFill(AnnotationStyleBar.colours[index])
            } else {
                viewModel.setTextFill(nil)
            }
        case "editor-text-border":
            viewModel.setTextBorder(argument == "1")
        case "editor-undo":
            viewModel.undo()
        case "editor-export":
            Task { @MainActor in
                guard let png = await viewModel.renderPNGData() else { return report("editor-export: failed") }
                try? png.write(to: URL(fileURLWithPath: argument))
                report("editor-export: \(png.count) bytes")
            }
            return
        case "editor-state":
            break
        default:
            return report("\(name): unknown or bad arguments")
        }
        after(0.8) { report(state(command)) }
    }

    private static func state(_ after: String) -> String {
        let controller = EditorWindowController.shared
        guard let window = controller.currentWindow, let viewModel = controller.debugViewModel else {
            return "\(after) | editor: closed"
        }
        let marks = viewModel.annotations.enumerated().map { index, item -> String in
            let selected = item.id == viewModel.selectedAnnotationID ? ">" : " "
            let frame = item.boundingBox.integral
            var line = "\(selected)\(index) \(kind(item)) \(AnnotationStyleBar.colourName(item.color)) "
            line += "[\(Int(frame.minX)),\(Int(frame.minY)) \(Int(frame.width))x\(Int(frame.height))]"
            if case .arrow(let start, let end) = item.type {
                line += " \(Int(start.x)),\(Int(start.y))->\(Int(end.x)),\(Int(end.y))"
            }
            if case .text(_, let text, let size) = item.type {
                let fill = item.textFill.map { AnnotationStyleBar.colourName($0) } ?? "none"
                line += " text=\"\(text)\" size=\(Int(size)) fill=\(fill) border=\(item.textBorder)"
            }
            return line
        }
        var prompt = "none"
        if let alert = EditorDebugState.discardPrompt, window.attachedSheet === alert.window {
            let buttons = alert.buttons.map { $0.title + ($0.keyEquivalent == "\r" ? " (default)" : "") }
            prompt = "\(alert.messageText) [\(buttons.joined(separator: ", "))]"
        }
        let lines = [
            "\(after) | editor: open, tool \(viewModel.activeTool.rawValue), colour \(AnnotationStyleBar.colourName(viewModel.selectedColor))",
            "sheet: \(window.attachedSheet != nil) prompt: \(prompt)",
            "canUndo: \(viewModel.canUndo) hasMarks: \(viewModel.hasMarks) pointer: \(EditorDebugState.pointerTarget) press: \(EditorDebugState.lastPress.map { "\(Int($0.point.x)),\(Int($0.point.y)) \($0.target)" } ?? "none")",
            "canvas: \(EditorDebugState.canvasFrame.integral) scale \(String(format: "%.3f", EditorDebugState.canvasScale))",
        ]
        return (lines + marks).joined(separator: "\n")
    }

    private static func kind(_ item: AnnotationItem) -> String {
        switch item.type {
        case .arrow: return "arrow"
        case .rectangle: return "rectangle"
        case .ellipse: return "ellipse"
        case .text: return "text"
        case .highlighter: return "highlight"
        case .redaction: return "redaction"
        }
    }

    private static func after(_ seconds: Double, _ work: @escaping @MainActor () -> Void) {
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds) { MainActor.assumeIsolated { work() } }
    }

    private static func postKey(_ code: UInt16, characters: String, to window: NSWindow) {
        for type in [NSEvent.EventType.keyDown, .keyUp] {
            if let event = NSEvent.keyEvent(
                with: type, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                windowNumber: window.windowNumber, context: nil, characters: characters,
                charactersIgnoringModifiers: characters, isARepeat: false, keyCode: code
            ) {
                NSApp.postEvent(event, atStart: false)
            }
        }
    }

    /// A press, drag and release through the window's own event queue, so SwiftUI's gesture
    /// sees what a mouse would send.
    private static func postDrag(from start: CGPoint, to end: CGPoint, in window: NSWindow, steps: Int) {
        let frame = EditorDebugState.canvasFrame
        let scale = EditorDebugState.canvasScale
        // SwiftUI's global frame counts from the top of the window, title bar included.
        let height = window.frame.height
        func windowPoint(_ p: CGPoint) -> NSPoint {
            NSPoint(x: frame.minX + p.x * scale, y: height - (frame.minY + p.y * scale))
        }
        func post(_ type: NSEvent.EventType, _ p: CGPoint) {
            if let event = NSEvent.mouseEvent(
                with: type, location: windowPoint(p), modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1,
                pressure: type == .leftMouseUp ? 0 : 1
            ) {
                NSApp.postEvent(event, atStart: false)
            }
        }
        post(.leftMouseDown, start)
        for step in 0..<steps {
            let t = CGFloat(step + 1) / CGFloat(steps)
            post(.leftMouseDragged, CGPoint(x: start.x + (end.x - start.x) * t, y: start.y + (end.y - start.y) * t))
        }
        post(.leftMouseUp, end)
    }

    /// A made-up picture: a light card with a heading and rows, no real content.
    private static func samplePicture() -> CGImage? {
        let size = NSSize(width: 1200, height: 800)
        let picture = NSImage(size: size, flipped: true) { rect in
            NSColor(calibratedRed: 0.93, green: 0.92, blue: 0.9, alpha: 1).setFill()
            rect.fill()
            NSColor.white.setFill()
            NSBezierPath(roundedRect: NSRect(x: 48, y: 48, width: 1104, height: 704), xRadius: 20, yRadius: 20).fill()
            let heading: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 48, weight: .bold), .foregroundColor: NSColor.black]
            ("Sample settings" as NSString).draw(at: NSPoint(x: 96, y: 90), withAttributes: heading)
            let row: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 30), .foregroundColor: NSColor.darkGray]
            for (index, text) in ["Turn on sharing", "Keep a copy for a week", "Show the preview", "Play a sound"].enumerated() {
                (text as NSString).draw(at: NSPoint(x: 96, y: 210 + CGFloat(index) * 110), withAttributes: row)
            }
            return true
        }
        guard let tiff = picture.tiffRepresentation, let rep = NSBitmapImageRep(data: tiff) else { return nil }
        return rep.cgImage
    }

    /// One of each mark, placed where the checks expect them.
    private static func sampleState() -> CaptureEditorState {
        CaptureEditorState(annotations: [
            AnnotationItem(type: .rectangle(rect: CGRect(x: 80, y: 190, width: 400, height: 80), isFilled: false), color: .red, strokeWidth: 4),
            AnnotationItem(type: .ellipse(rect: CGRect(x: 600, y: 180, width: 220, height: 120), isFilled: false), color: .blue, strokeWidth: 4),
            AnnotationItem(type: .arrow(start: CGPoint(x: 900, y: 600), end: CGPoint(x: 600, y: 450)), color: .orange, strokeWidth: 6),
            AnnotationItem(type: .highlighter(points: [CGPoint(x: 96, y: 545), CGPoint(x: 300, y: 545), CGPoint(x: 460, y: 548)]), color: .yellow, strokeWidth: 8),
            AnnotationItem(type: .redaction(rect: CGRect(x: 96, y: 650, width: 300, height: 40)), color: .black, strokeWidth: 0),
            AnnotationItem(type: .text(rect: CGRect(x: 760, y: 360, width: 340, height: 40), text: "Check this", fontSize: 36),
                           color: .black, strokeWidth: 4, textFill: .yellow, textBorder: true),
        ])
    }
}
#endif
