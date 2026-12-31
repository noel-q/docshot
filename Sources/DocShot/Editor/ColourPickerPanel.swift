import AppKit
import SwiftUI

/// Any colour: a shade square, a hue bar, a hex code, the usual colours, or one from the screen.
struct ColourPickerPanel: View {
    /// Nil when the mark has no such colour, for example text with no fill.
    let colour: CodableColor?
    let allowsNone: Bool
    /// Nil hides the opacity slider.
    let opacity: Double?
    /// The group names one drag, so all of it undoes in one step.
    let change: (CodableColor?, _ group: String?) -> Void
    let changeOpacity: (Double, _ group: String) -> Void
    /// Nil hides the eyedropper.
    let pickFromScreen: (() -> Void)?

    @State private var shade: HueShade
    @State private var hex: String
    @State private var gesture = UUID().uuidString

    private static let square = CGSize(width: 208, height: 120)
    private static let barHeight: CGFloat = 14

    init(
        colour: CodableColor?, allowsNone: Bool, opacity: Double?,
        change: @escaping (CodableColor?, _ group: String?) -> Void,
        changeOpacity: @escaping (Double, _ group: String) -> Void = { _, _ in },
        pickFromScreen: (() -> Void)? = nil
    ) {
        self.colour = colour
        self.allowsNone = allowsNone
        self.opacity = opacity
        self.change = change
        self.changeOpacity = changeOpacity
        self.pickFromScreen = pickFromScreen
        let start = colour ?? .red
        _shade = State(initialValue: HueShade(start))
        _hex = State(initialValue: start.hexString)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Quiet.Space.s3) {
            shadeSquare
            hueBar
            HStack(spacing: Quiet.Space.s2) {
                TextField("Hex code", text: $hex)
                    .textFieldStyle(.roundedBorder)
                    .font(Quiet.Font.code)
                    .frame(width: 100)
                    .onSubmit { useHex() }
                    .onChange(of: hex) { _, typed in
                        if typed.replacingOccurrences(of: "#", with: "").count == 6 { useHex() }
                    }
                    .accessibilityLabel("Hex code")
                Spacer(minLength: 0)
                if let pickFromScreen {
                    EditorIconButton("eyedropper", help: "Pick from the screen", action: pickFromScreen)
                }
            }
            swatches
            if let opacity {
                MarkSlider(label: "Opacity", value: CGFloat(opacity) * 100, range: 10...100, step: 5, text: { "\(Int($0))%" }) {
                    changeOpacity(Double($0) / 100, $1)
                }
            }
        }
        .padding(Quiet.Space.s3)
        .frame(width: Self.square.width + Quiet.Space.s3 * 2)
        .onChange(of: colour) { _, new in
            // Changed from outside, by the eyedropper or by undo.
            if let new, !new.matches(shade.colour) { show(new) }
        }
    }

    private var shadeSquare: some View {
        ZStack {
            Rectangle().fill(HueShade(hue: shade.hue, saturation: 1, value: 1).colour.swiftUIColor)
            Rectangle().fill(LinearGradient(colors: [.white, .white.opacity(0)], startPoint: .leading, endPoint: .trailing))
            Rectangle().fill(LinearGradient(colors: [.black.opacity(0), .black], startPoint: .top, endPoint: .bottom))
            knob.position(x: CGFloat(shade.saturation) * Self.square.width, y: CGFloat(1 - shade.value) * Self.square.height)
        }
        .frame(width: Self.square.width, height: Self.square.height)
        .clipShape(RoundedRectangle(cornerRadius: Quiet.Radius.xs, style: .continuous))
        .contentShape(Rectangle())
        .gesture(
            DragGesture(minimumDistance: 0)
                .onChanged { value in
                    shade.saturation = part(value.location.x, of: Self.square.width)
                    shade.value = 1 - part(value.location.y, of: Self.square.height)
                    send()
                }
                .onEnded { _ in gesture = UUID().uuidString }
        )
        .accessibilityLabel("Shade")
    }

    private var hueBar: some View {
        let colours = stride(from: 0.0, through: 360, by: 60).map {
            HueShade(hue: $0, saturation: 1, value: 1).colour.swiftUIColor
        }
        return ZStack {
            Capsule().fill(LinearGradient(colors: colours, startPoint: .leading, endPoint: .trailing))
            knob.position(x: CGFloat(shade.hue / 360) * Self.square.width, y: Self.barHeight / 2)
        }
        .frame(width: Self.square.width, height: Self.barHeight)
        .contentShape(Rectangle())
        .gesture(
            DragGesture(minimumDistance: 0)
                .onChanged { value in
                    // Just short of the end: 360 is red again, and the knob would jump back.
                    shade.hue = min(part(value.location.x, of: Self.square.width) * 360, 359.9)
                    send()
                }
                .onEnded { _ in gesture = UUID().uuidString }
        )
        .accessibilityLabel("Hue")
    }

    private var knob: some View {
        Circle()
            .strokeBorder(Color.white, lineWidth: 2)
            .frame(width: 12, height: 12)
            .shadow(color: .black.opacity(0.6), radius: 1)
            .allowsHitTesting(false)
    }

    private var swatches: some View {
        HStack(spacing: Quiet.Space.s1) {
            if allowsNone {
                ColourSwatch(colour: nil, isSelected: colour == nil, name: "None") { change(nil, nil) }
            }
            ForEach(AnnotationStyleBar.colours.indices, id: \.self) { index in
                let choice = AnnotationStyleBar.colours[index]
                ColourSwatch(colour: choice, isSelected: choice.matches(colour), name: AnnotationStyleBar.colourName(choice)) {
                    show(choice)
                    change(choice, nil)
                }
            }
        }
    }

    private func part(_ value: CGFloat, of length: CGFloat) -> Double { Double(min(max(value / length, 0), 1)) }

    private func show(_ new: CodableColor) {
        shade = HueShade(new)
        hex = new.hexString
    }

    private func send() {
        hex = shade.colour.hexString
        change(shade.colour, gesture)
    }

    private func useHex() {
        // Also runs when the square or the bar writes the code here: then nothing is new.
        guard let typed = CodableColor(hex: hex), !typed.matches(shade.colour) else { return }
        shade = HueShade(typed)
        change(typed, nil)
    }
}

/// One round colour to pick; an empty one with a slash means none.
struct ColourSwatch: View {
    @ObservedObject var themeController = ThemeController.shared
    let colour: CodableColor?
    let isSelected: Bool
    let name: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            ColourDot(colour: colour)
                .padding(Quiet.Space.s1)
                .overlay(Circle().strokeBorder(isSelected ? Quiet.accentEdge : Color.clear, lineWidth: 2))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .help(name)
        .accessibilityLabel(name)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

struct ColourDot: View {
    let colour: CodableColor?
    private let size = Quiet.Space.s4

    var body: some View {
        ZStack {
            if let colour {
                Circle().fill(colour.swiftUIColor)
            } else {
                Path { path in
                    path.move(to: CGPoint(x: size * 0.85, y: size * 0.15))
                    path.addLine(to: CGPoint(x: size * 0.15, y: size * 0.85))
                }
                .stroke(Quiet.inkMuted, lineWidth: 1.5)
            }
        }
        .frame(width: size, height: size)
        .overlay(Circle().strokeBorder(colour == nil ? Quiet.inkMuted : Quiet.line, lineWidth: 1))
    }
}

/// A slider with its name and value. One drag shares one group, so it undoes in one step.
struct MarkSlider: View {
    let label: String
    let value: CGFloat
    let range: ClosedRange<CGFloat>
    var step: CGFloat = 1
    var text: (CGFloat) -> String = { "\(Int($0.rounded()))" }
    let change: (CGFloat, _ group: String) -> Void

    @State private var gesture = UUID().uuidString

    var body: some View {
        HStack(spacing: Quiet.Space.s2) {
            Text(label)
                .font(Quiet.Font.caption)
                .foregroundStyle(Quiet.inkMuted)
                .fixedSize()
            Slider(
                value: Binding(get: { value }, set: { change(($0 / step).rounded() * step, gesture) }),
                in: range,
                onEditingChanged: { editing in if !editing { gesture = UUID().uuidString } }
            )
            .controlSize(.mini)
            .frame(width: 80)
            .accessibilityLabel(label)
            Text(text(value))
                .font(Quiet.Font.caption.monospacedDigit())
                .foregroundStyle(Quiet.inkMuted)
                .frame(minWidth: 24, alignment: .leading)
        }
    }
}

/// Picks one colour from anywhere on the screen with macOS's own magnifier.
@MainActor
enum ScreenColourPicker {
    /// `picked` is not called when the person presses Escape.
    static func pick(_ picked: @escaping @MainActor @Sendable (CodableColor) -> Void) {
        NSColorSampler().show { colour in
            guard let colour = colour?.usingColorSpace(.sRGB) else { return }
            let found = CodableColor(
                red: Double(colour.redComponent), green: Double(colour.greenComponent), blue: Double(colour.blueComponent)
            )
            Task { @MainActor in picked(found) }
        }
    }
}
