import SwiftUI

/// Everything on one display's capture screen except the picture and the marks: the toolbar and
/// what follows the pointer. Presses beside the toolbar go through to the canvas under it.
struct CaptureToolbarOverlay: View {
    /// Redraws this view when the colour theme changes (C0.7).
    @ObservedObject private var themeController = ThemeController.shared
    @ObservedObject var model: CaptureScreenModel
    @ObservedObject var readout: ColorReadoutModel
    /// This display in desktop pixels, and how many of them make a point.
    let area: CGRect
    let scale: CGFloat
    /// Where the toolbar is, so its view knows which presses are for it; nil while it is away.
    let toolbarMoved: (CGRect?) -> Void

    @State private var toolbarSize: CGSize = .zero

    var body: some View {
        GeometryReader { geometry in
            ZStack(alignment: .topLeading) {
                Color.clear
                hints(screen: geometry.size)
                if model.bar.display == area {
                    toolbar(screen: geometry.size)
                }
            }
        }
        .ignoresSafeArea()
    }

    private func local(_ rect: CGRect) -> CGRect {
        CGRect(
            x: (rect.minX - area.minX) / scale, y: (rect.minY - area.minY) / scale,
            width: rect.width / scale, height: rect.height / scale
        )
    }

    private func local(_ point: CGPoint) -> CGPoint {
        CGPoint(x: (point.x - area.minX) / scale, y: (point.y - area.minY) / scale)
    }

    // MARK: Toolbar

    private func toolbar(screen: CGSize) -> some View {
        let origin = CaptureGeometry.toolbarOrigin(size: toolbarSize, screen: screen, region: model.bar.region.map { local($0) })
        let isShown = !model.bar.isAway && toolbarSize != .zero
        return CaptureToolbar(model: model)
            .fixedSize()
            .background(GeometryReader { proxy in
                Color.clear.onChange(of: proxy.size, initial: true) { _, size in toolbarSize = size }
            })
            .opacity(isShown ? 1 : 0)
            .offset(x: origin.x, y: origin.y)
            .onChange(of: isShown ? CGRect(origin: origin, size: toolbarSize) : nil, initial: true) { _, frame in
                toolbarMoved(frame)
            }
            .onDisappear { toolbarMoved(nil) }
    }

    // MARK: Hints

    @ViewBuilder
    private func hints(screen: CGSize) -> some View {
        let pointer = local(model.hints.pointer)
        let isHere = area.contains(model.hints.pointer)
        if let label = model.hints.label {
            if let labelled = model.hints.labelled {
                if labelled.intersects(area) {
                    let box = local(labelled)
                    pill(label).offset(x: max(4, box.minX), y: box.minY > 32 ? box.minY - 28 : box.minY + 6)
                }
            } else if isHere {
                pill(label).offset(x: pointer.x + 16, y: pointer.y + 16)
            }
        }
        if isHere, model.hints.showsLens, let grid = readout.magnifierGrid {
            let side = MagnifierView.renderedSize
            MagnifierView(grid: grid)
                .position(CaptureGeometry.besidePointer(pointer, size: CGSize(width: side, height: side), screen: screen))
        }
        if isHere, model.hints.showsLens {
            VStack(spacing: Quiet.Space.s2) {
                if model.hints.showsHelp {
                    pill(help)
                }
                colourChip
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
            .padding(.bottom, Quiet.Space.s12)
        }
    }

    private var help: String {
        let keys = model.session.keys
        var parts = ["⌥ keeps it open"]
        if keys[.everything] != nil { parts.append("\(keys.label(.everything)) takes everything") }
        if keys[.thisDisplay] != nil { parts.append("\(keys.label(.thisDisplay)) takes this display") }
        return "Drag a region or click a window. \(parts.joined(separator: ", ")). esc cancels."
    }

    private func pill(_ text: String) -> some View {
        Text(text)
            .font(Quiet.Font.caption.monospacedDigit())
            .foregroundStyle(.white)
            .lineLimit(1)
            .padding(.horizontal, Quiet.Space.s2)
            .padding(.vertical, Quiet.Space.s1)
            .background(Capsule().fill(Color.black.opacity(0.8)))
            .fixedSize()
    }

    /// The colour under the pointer. Shown only; nothing is written to the clipboard.
    private var colourChip: some View {
        HStack(spacing: Quiet.Space.s2) {
            if readout.isUnavailable {
                Image(systemName: "eyedropper")
                Text("Sampling unavailable on this display")
            } else {
                RoundedRectangle(cornerRadius: 3)
                    .fill(readout.swatchColor ?? Color.white.opacity(0.15))
                    .frame(width: 14, height: 14)
                    .overlay(RoundedRectangle(cornerRadius: 3).stroke(Color.white.opacity(0.5), lineWidth: 1))
                Text(readout.hexText)
                Text(readout.rgbText).opacity(0.75)
                Text(readout.hslText).opacity(0.75)
            }
        }
        .font(.system(size: 12, weight: .medium, design: .monospaced))
        .foregroundStyle(.white)
        .padding(.horizontal, Quiet.Space.s3)
        .padding(.vertical, Quiet.Space.s1)
        .background(Capsule().fill(Color.black.opacity(0.8)))
    }
}

/// The tools, with the options for the tool or mark in use on a second row, and the finishing
/// buttons once a region is open.
private struct CaptureToolbar: View {
    @ObservedObject var model: CaptureScreenModel
    @AppStorage(CaptureSettings.Key.keepsRegion) private var keepsRegion = false
    @AppStorage(CaptureSettings.Key.copiesAutomatically) private var copiesAutomatically = true
    @AppStorage(CaptureSettings.Key.cardTakesKeyboard) private var cardTakesKeyboard = false
    @State private var showsSettings = false

    var body: some View {
        let bar = model.bar
        VStack(spacing: Quiet.Space.s2) {
            panel {
                HStack(spacing: Quiet.Space.s2) {
                    MarkToolButtons(tools: AnnotationTool.captureTools, activeTool: bar.tool, tooltip: { tooltip($0) }) { tool in
                        model.act { $0.setTool(tool) }
                    }
                    QuietRule(vertical: true)
                    EditorIconButton("arrow.uturn.backward", help: keys.titled("Undo", .undo), disabled: !bar.canUndo) { model.act { $0.undo() } }
                    EditorIconButton("arrow.uturn.forward", help: keys.titled("Redo", .redo), disabled: !bar.canRedo) { model.act { $0.redo() } }
                    if bar.canBringBack {
                        EditorIconButton("clock.arrow.circlepath", help: keys.titled("Bring back the last drawings", .bringBack)) {
                            model.act { $0.bringBack() }
                        }
                    }
                    EditorIconButton("gearshape", help: "Capture settings") {
                        model.openPicker = nil
                        showsSettings.toggle()
                    }
                    EditorIconButton("xmark", help: "Cancel this capture (esc)") { model.perform { $0.cancel() } }
                    if bar.region != nil {
                        QuietRule(vertical: true)
                        finishButtons
                    }
                }
            }
            if showsSettings { panel { settings } }
            if let tool = bar.styledTool {
                let row = MarkOptionsRow(
                    tool: tool,
                    style: bar.style,
                    openPicker: $model.openPicker,
                    usesPopover: false,
                    change: { group, change in model.perform { $0.setStyle(group: group, change) } },
                    pickFromScreen: { target in model.act { $0.setTool(.eyedropper, target: target) } },
                    keys: keys
                )
                panel { row }
                if let target = model.openPicker {
                    panel { row.picker(for: target) }
                }
            }
        }
    }

    private var keys: Keymap { model.session.keys }

    private func tooltip(_ tool: AnnotationTool) -> String {
        tool == .region ? keys.titled("Region", .region) : tool.tooltip(key: keys.label(tool.command))
    }

    /// A button's name with its shortcut beside it, if it has one.
    private func title(_ name: String, _ command: KeyCommand) -> String {
        keys[command] == nil ? name : "\(name)  \(keys.label(command))"
    }

    private var finishButtons: some View {
        HStack(spacing: Quiet.Space.s2) {
            finishButton(title("Float", .float), .float, "Keep it on top of other windows")
            finishButton(title("Save…", .save), .save, "Save a PNG")
            finishButton(title("Edit", .edit), .edit, "Open it in the editor")
            Button {
                model.act { $0.finish(.copy) }
            } label: {
                AccentButtonLabel(title("Copy", .copy))
            }
            .buttonStyle(.borderedProminent)
            .tint(Quiet.accent)
            .help("Copy to the clipboard")
        }
    }

    private func finishButton(_ title: String, _ how: CaptureFinish, _ help: String) -> some View {
        Button(title) { model.act { $0.finish(how) } }
            .help(help)
    }

    /// The settings that change what letting go does, within reach. A panel of its own, not a
    /// menu: these windows are above the level menus open at.
    private var settings: some View {
        VStack(alignment: .leading, spacing: Quiet.Space.s2) {
            Toggle("Copy to the clipboard automatically", isOn: $copiesAutomatically)
            Toggle("Keep the region open after selecting it", isOn: Binding(
                get: { keepsRegion },
                set: { isOn in
                    keepsRegion = isOn
                    model.perform { $0.keepsRegion = isOn }
                }
            ))
            Toggle("Give the card the keyboard after a screenshot", isOn: $cardTakesKeyboard)
            Button(title("Take the picture again", .retake)) { model.retake() }
        }
        .toggleStyle(.checkbox)
        .font(Quiet.Font.ui)
        .foregroundStyle(Quiet.ink)
        .padding(.vertical, Quiet.Space.s2)
    }

    private func panel(@ViewBuilder _ content: () -> some View) -> some View {
        content()
            .padding(.horizontal, Quiet.Space.s3)
            .padding(.vertical, Quiet.Space.s1)
            .background(RoundedRectangle(cornerRadius: Quiet.Radius.md, style: .continuous).fill(Quiet.surface))
            .overlay(RoundedRectangle(cornerRadius: Quiet.Radius.md, style: .continuous).strokeBorder(Quiet.line, lineWidth: 1))
            .shadow(color: .black.opacity(0.3), radius: 8, y: 3)
    }
}
