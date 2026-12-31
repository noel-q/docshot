import AppKit
import SwiftUI

/// Asks for one shortcut and says what stands in its way before it is used.
struct CustomShortcutRecorder: View {
    let command: KeyCommand
    /// Called with the shortcut and the key that was pressed.
    let onSave: (KeyChord, UInt32) -> Void

    @ObservedObject private var keySettings = KeySettings.shared
    @Environment(\.dismiss) private var dismiss
    @State private var captured: Captured?

    private struct Captured: Equatable {
        let chord: KeyChord
        let keyCode: UInt32
        /// Something outside DocShot has it.
        let isUsedByMacOS: Bool
    }

    private var problem: KeyProblem? {
        captured.flatMap { keySettings.map.problem(with: $0.chord, for: command) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Quiet.Space.s4) {
            Text("\(command.name) shortcut")
                .font(Quiet.Font.headline)
                .foregroundStyle(Quiet.ink)

            Text(instructions)
                .font(Quiet.Font.nativeBody)
                .foregroundStyle(Quiet.inkMuted)
                .fixedSize(horizontal: false, vertical: true)

            ShortcutCaptureField(
                display: captured?.chord.label ?? keySettings.map.label(command),
                takesEscape: command == .cardClose,
                onCapture: { chord, keyCode in
                    captured = Captured(chord: chord, keyCode: keyCode, isUsedByMacOS: KeyLayout.isUsedByMacOS(chord))
                },
                onCancel: { dismiss() }
            )
            .frame(height: 44)

            if let message {
                Label(message, systemImage: "exclamationmark.triangle")
                    .font(Quiet.Font.caption)
                    .foregroundStyle(Quiet.danger)
                    .fixedSize(horizontal: false, vertical: true)
            }

            HStack {
                Spacer()
                Button("Cancel") { dismiss() }
                Button {
                    guard let captured else { return }
                    onSave(captured.chord, captured.keyCode)
                    dismiss()
                } label: {
                    AccentButtonLabel(answer)
                }
                .buttonStyle(.borderedProminent)
                .tint(DesignTokens.primaryAccent)
                .disabled(captured == nil || problem?.isBlocked == true)
            }
        }
        .padding(Quiet.Space.s6)
        .frame(width: 440)
        .background(Quiet.canvas)
        // Otherwise DocShot's own shortcuts would act instead of arriving here.
        .onAppear { HotkeyService.shared.setPaused(true) }
        .onDisappear { HotkeyService.shared.setPaused(false) }
        // Settings closes when another app comes forward, which may not say that this went.
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didResignActiveNotification)) { _ in
            HotkeyService.shared.setPaused(false)
            dismiss()
        }
    }

    private var instructions: String {
        switch command.scope {
        case .anywhere: return "Press the keys. It works in every app, so add ⌘, ⌃ or ⌥."
        case .capture: return "Press the keys. One key by itself is fine here."
        case .card: return "Press the keys. One key by itself works for a few seconds after you move the pointer over a card."
        }
    }

    private var message: String? {
        if let problem { return problem.message }
        guard let captured, captured.isUsedByMacOS else { return nil }
        return "macOS uses \(captured.chord.label) too, so it may not reach DocShot. macOS’s shortcuts are in System Settings, under Keyboard."
    }

    /// A key that something else has moves only when the person says so.
    private var answer: String {
        guard let problem, !problem.isBlocked else { return message == nil ? "Use shortcut" : "Use it anyway" }
        return problem.owner == nil ? "Use it anyway" : "Use it here instead"
    }
}

private struct ShortcutCaptureField: NSViewRepresentable {
    let display: String
    let takesEscape: Bool
    let onCapture: (KeyChord, UInt32) -> Void
    let onCancel: () -> Void

    func makeNSView(context: Context) -> ShortcutCaptureNSView {
        let view = ShortcutCaptureNSView()
        updateNSView(view, context: context)
        return view
    }

    func updateNSView(_ nsView: ShortcutCaptureNSView, context: Context) {
        nsView.display = display
        nsView.takesEscape = takesEscape
        nsView.onCapture = onCapture
        nsView.onCancel = onCancel
        nsView.needsDisplay = true
    }
}

private final class ShortcutCaptureNSView: NSView {
    var display = ""
    var takesEscape = false
    var onCapture: ((KeyChord, UInt32) -> Void)?
    var onCancel: (() -> Void)?
    private var keyMonitor: Any?

    override var acceptsFirstResponder: Bool { true }

    private var isDark: Bool {
        effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
    }

    /// Listens ahead of the window's buttons and menus, or Return, Escape and Cmd+Q would never
    /// get as far as this view.
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if let keyMonitor { NSEvent.removeMonitor(keyMonitor) }
        keyMonitor = nil
        guard window != nil else { return }
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, event.window === self.window else { return event }
            self.heard(event)
            return nil
        }
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.window?.makeFirstResponder(self)
        }
    }

    private func heard(_ event: NSEvent) {
        guard !event.isARepeat, let chord = KeyLayout.chord(of: event) else { return }
        if chord == KeyChord("esc"), !takesEscape {
            onCancel?()
        } else {
            // The keypad's Enter is Return.
            onCapture?(chord, UInt32(chord.fixedKeyCode ?? event.keyCode))
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        // Quiet: a raised field (`surface-raised`, `radius-sm`) with the chord in `ink`.
        NSColor(quietRGBA: QuietTokens.surfaceRaised.value(isDark: isDark)).setFill()
        NSBezierPath(roundedRect: bounds, xRadius: QuietTokens.radiusSm, yRadius: QuietTokens.radiusSm).fill()

        let attributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedSystemFont(ofSize: 17, weight: .medium),
            .foregroundColor: NSColor(quietRGBA: QuietTokens.ink.value(isDark: isDark))
        ]
        let size = (display as NSString).size(withAttributes: attributes)
        (display as NSString).draw(
            at: CGPoint(x: (bounds.width - size.width) / 2, y: (bounds.height - size.height) / 2),
            withAttributes: attributes
        )
    }
}
