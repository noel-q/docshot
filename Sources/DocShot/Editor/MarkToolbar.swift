import SwiftUI

/// The tool buttons of the editor and the capture screen. The accent marks the tool in use.
struct MarkToolButtons: View {
    let tools: [AnnotationTool]
    let activeTool: AnnotationTool
    /// The capture screen calls its crop tool Region.
    var tooltip: (AnnotationTool) -> String = { $0.tooltip }
    let choose: (AnnotationTool) -> Void

    var body: some View {
        HStack(spacing: Quiet.Space.s1) {
            ForEach(tools) { tool in
                ChoiceButton(isSelected: activeTool == tool, help: tooltip(tool), action: { choose(tool) }) {
                    Image(systemName: tool.systemImage)
                        .font(Quiet.Font.ui)
                        .frame(width: Quiet.Space.s8, height: Quiet.Space.s8)
                }
            }
        }
    }
}

/// One of several choices, or a switch that stays on: the accent behind it when chosen, and a
/// tint of it when pointed at.
struct ChoiceButton<Content: View>: View {
    /// Redraws this button when the accent changes.
    @ObservedObject var themeController = ThemeController.shared
    let isSelected: Bool
    let help: String
    let action: () -> Void
    @ViewBuilder let label: Content

    @State private var hovering = false

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Quiet.Radius.sm, style: .continuous)
        Button(action: action) {
            label
                .foregroundStyle(isSelected ? Quiet.onAccent : hovering ? Quiet.ink : Quiet.inkMuted)
                .background(shape.fill(isSelected ? Quiet.accent : hovering ? Quiet.accentSoft : Color.clear))
                .overlay(shape.strokeBorder(isSelected ? Quiet.accentEdge : Color.clear, lineWidth: 1))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help(help)
        .accessibilityLabel(help)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

/// The options for the tool in use, or for the selected mark. Those that do nothing yet are
/// greyed out in place, so the row never moves under the pointer.
struct MarkOptionsRow: View {
    typealias Change = (_ group: String?, _ change: (inout MarkStyle) -> Void) -> Void

    let tool: AnnotationTool?
    let style: MarkStyle
    /// Which colour's picker is open.
    @Binding var openPicker: MarkColour?
    /// The editor opens the picker as a popover. The capture screen shows it under this row
    /// itself, because its windows are above the level popovers open at.
    let usesPopover: Bool
    let change: Change
    let pickFromScreen: (MarkColour) -> Void
    /// The shortcuts to show in tooltips.
    var keys: Keymap = .defaults

    static let height: CGFloat = 40

    var body: some View {
        HStack(spacing: Quiet.Space.s3) {
            if let tool {
                let options = MarkOption.options(for: tool)
                ForEach(Array(options.enumerated()), id: \.element) { index, option in
                    if index > 0 { QuietRule(vertical: true) }
                    let applies = option.applies(to: tool, style: style)
                    control(option, for: tool)
                        .disabled(!applies)
                        .opacity(applies ? 1 : 0.35)
                }
                if options.isEmpty { hint("Redactions are always solid black.") }
            } else {
                hint("Choose a tool, or select a mark to change it.")
            }
        }
        .frame(height: Self.height)
    }

    private func hint(_ text: String) -> some View {
        Text(text)
            .font(Quiet.Font.caption)
            .foregroundStyle(Quiet.inkMuted)
            .fixedSize()
    }

    @ViewBuilder
    private func control(_ option: MarkOption, for tool: AnnotationTool) -> some View {
        switch option {
        case .colour:
            HStack(spacing: Quiet.Space.s1) {
                colourButton(.main, title: "Any colour", label: nil)
                ForEach(AnnotationStyleBar.colours.indices, id: \.self) { index in
                    let choice = AnnotationStyleBar.colours[index]
                    ColourSwatch(
                        colour: choice, isSelected: choice.matches(style.colour), name: AnnotationStyleBar.colourName(choice)
                    ) { change(nil) { $0.colour = choice } }
                }
            }
        case .shape:
            HStack(spacing: Quiet.Space.s1) {
                ForEach(ShapeFill.allCases, id: \.self) { shape in
                    ChoiceButton(isSelected: style.shape == shape, help: Self.name(shape), action: {
                        change(nil) { $0.shape = shape }
                    }) { small(Image(systemName: Self.symbol(shape))) }
                }
            }
        case .fill:
            colourButton(.fill, title: "Fill", label: "Fill")
        case .textFill:
            colourButton(.textFill, title: "Fill behind the text", label: "Fill")
        case .textBorder:
            colourButton(.textBorder, title: "Border round the text", label: "Border")
        case .width:
            slider(.width, tool == .step ? "Size" : "Thickness")
        case .corner:
            slider(.cornerRadius, "Corners")
        case .textSize:
            slider(.textSize, "Size")
        case .strength:
            slider(.strength, "Strength")
        case .dash:
            HStack(spacing: Quiet.Space.s1) {
                ForEach(LineDash.allCases, id: \.self) { dash in
                    ChoiceButton(isSelected: style.extras.dash == dash, help: Self.name(dash), action: {
                        change(nil) { $0.extras.dash = dash }
                    }) { small(DashSample(dash: dash)) }
                }
            }
        case .heads:
            HStack(spacing: Quiet.Space.s1) {
                ForEach(ArrowHeads.allCases, id: \.self) { heads in
                    ChoiceButton(isSelected: style.extras.heads == heads, help: Self.name(heads), action: {
                        change(nil) { $0.extras.heads = heads }
                    }) { small(Image(systemName: Self.symbol(heads))) }
                }
            }
        case .stepLabels:
            HStack(spacing: Quiet.Space.s1) {
                ForEach(StepLabels.allCases, id: \.self) { labels in
                    let isNumbers = labels == .numbers
                    ChoiceButton(isSelected: style.extras.stepLabels == labels, help: isNumbers ? "Numbers" : "Letters", action: {
                        change(nil) { $0.extras.stepLabels = labels }
                    }) { word(isNumbers ? "1 2" : "A B") }
                }
            }
        case .textStyle:
            HStack(spacing: Quiet.Space.s1) {
                let bold = style.extras.bold, italic = style.extras.italic
                ChoiceButton(isSelected: bold, help: "Bold", action: { change(nil) { $0.extras.bold = !bold } }) {
                    small(Image(systemName: "bold"))
                }
                ChoiceButton(isSelected: italic, help: "Italic", action: { change(nil) { $0.extras.italic = !italic } }) {
                    small(Image(systemName: "italic"))
                }
            }
        case .shadow:
            let shadow = style.extras.shadow
            ChoiceButton(isSelected: shadow, help: "Shadow", action: { change(nil) { $0.extras.shadow = !shadow } }) {
                word("Shadow")
            }
        }
    }

    private func small(_ content: some View) -> some View {
        content.font(Quiet.Font.ui).frame(width: 28, height: Quiet.Space.s6)
    }

    private func word(_ text: String) -> some View {
        Text(text)
            .font(Quiet.Font.ui)
            .fixedSize()
            .padding(.horizontal, Quiet.Space.s2)
            .frame(height: Quiet.Space.s6)
    }

    private func sizeHelp(_ limit: MarkLimit, _ label: String) -> String {
        let labels = [keys.label(.smaller), keys.label(.bigger)].filter { !$0.isEmpty }
        return limit == .cornerRadius || labels.isEmpty ? label : "\(label) (\(labels.joined(separator: " and ")))"
    }

    private func slider(_ limit: MarkLimit, _ label: String) -> some View {
        MarkSlider(label: label, value: style[limit], range: limit.range) { value, group in
            change(group) { $0[limit] = value }
        }
        .help(sizeHelp(limit, label))
    }

    // MARK: Colours

    @ViewBuilder
    private func colourButton(_ target: MarkColour, title: String, label: String?) -> some View {
        let button = ChoiceButton(isSelected: openPicker == target, help: title, action: {
            openPicker = openPicker == target ? nil : target
        }) {
            HStack(spacing: Quiet.Space.s1) {
                ColourDot(colour: target.value(in: style))
                if let label { Text(label).font(Quiet.Font.ui).fixedSize() }
                Image(systemName: "chevron.down").font(.system(size: 9, weight: .semibold))
            }
            .padding(.horizontal, Quiet.Space.s2)
            .frame(height: Quiet.Space.s6)
        }
        if usesPopover {
            button.popover(isPresented: Binding(
                get: { openPicker == target },
                set: { if !$0, openPicker == target { openPicker = nil } }
            ), arrowEdge: .bottom) { picker(for: target) }
        } else {
            button
        }
    }

    /// The picker for one of the mark's colours; the capture screen places it itself.
    func picker(for target: MarkColour) -> some View {
        ColourPickerPanel(
            colour: target.value(in: style),
            allowsNone: target.isOptional,
            opacity: target.hasOpacity(for: tool, style: style) ? style.extras.fillOpacity : nil,
            change: { colour, group in change(group) { target.set(colour, in: &$0) } },
            changeOpacity: { opacity, group in change(group) { $0[.fillOpacity] = CGFloat(opacity) } },
            pickFromScreen: {
                openPicker = nil
                pickFromScreen(target)
            }
        )
        .id(target)
    }

    // MARK: Names and symbols

    private static func name(_ shape: ShapeFill) -> String {
        switch shape {
        case .outline: return "Outline"
        case .filled: return "Filled"
        case .both: return "Outline and fill"
        }
    }

    private static func symbol(_ shape: ShapeFill) -> String {
        switch shape {
        case .outline: return "square"
        case .filled: return "square.fill"
        case .both: return "square.inset.filled"
        }
    }

    private static func name(_ dash: LineDash) -> String {
        switch dash {
        case .solid: return "Solid line"
        case .dash: return "Dashed line"
        case .dot: return "Dotted line"
        case .dashDot: return "Dash and dot line"
        }
    }

    private static func name(_ heads: ArrowHeads) -> String {
        switch heads {
        case .end: return "Solid arrowhead"
        case .both: return "Arrowhead at both ends"
        case .open: return "Open arrowhead"
        }
    }

    private static func symbol(_ heads: ArrowHeads) -> String {
        switch heads {
        case .end: return "arrowtriangle.right.fill"
        case .both: return "arrow.left.and.right"
        case .open: return "chevron.right"
        }
    }
}

/// A short line in one of the dash patterns.
private struct DashSample: View {
    let dash: LineDash

    var body: some View {
        Path { path in
            path.move(to: CGPoint(x: 2, y: 5))
            path.addLine(to: CGPoint(x: 22, y: 5))
        }
        .stroke(style: StrokeStyle(lineWidth: 2, lineCap: dash.lineCap, dash: dash.pattern(width: 2)))
        .frame(width: 24, height: 10)
    }
}
