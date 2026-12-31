import Foundation

public enum AnnotationTool: String, CaseIterable, Identifiable, Sendable {
    case select = "Select / Move"
    case arrow = "Arrow"
    case rectangle = "Rectangle"
    case ellipse = "Ellipse"
    case text = "Text"
    case highlighter = "Highlighter"
    case redaction = "Redaction"
    case crop = "Crop"
    case line = "Line"
    case pen = "Pen"
    case step = "Step number"
    case blur = "Blur"
    case pixelate = "Pixelate"
    case eyedropper = "Pick a colour from the screen"

    public var id: String { rawValue }

    /// The image editor's toolbar, left to right.
    public static let editorTools: [AnnotationTool] = [
        .select, .rectangle, .ellipse, .arrow, .line, .pen, .text, .step, .highlighter,
        .redaction, .blur, .pixelate, .eyedropper, .crop,
    ]

    /// The capture screen's toolbar: the same tools, with the region first (see `region`).
    public static let captureTools: [AnnotationTool] = [region] + editorTools.filter { $0 != region }

    /// The video editor draws only these: its preview and its export know no others.
    public static let videoTools: [AnnotationTool] = [
        .select, .arrow, .rectangle, .ellipse, .text, .highlighter, .redaction, .crop,
    ]

    /// On the capture screen the crop tool chooses the region: the same job on the same key.
    public static let region = AnnotationTool.crop

    /// Whether a press with this tool makes a mark.
    public var drawsMarks: Bool {
        switch self {
        case .select, .crop, .eyedropper: return false
        default: return true
        }
    }

    public var systemImage: String {
        switch self {
        case .select: return "cursorarrow"
        case .arrow: return "arrow.up.right"
        case .rectangle: return "square"
        case .ellipse: return "circle"
        case .text: return "textformat"
        case .highlighter: return "pencil.tip"
        case .redaction: return "eye.slash"
        case .crop: return "crop"
        case .line: return "line.diagonal"
        case .pen: return "scribble"
        case .step: return "1.circle"
        case .blur: return "drop"
        case .pixelate: return "square.grid.3x3"
        case .eyedropper: return "eyedropper"
        }
    }

    /// The usual key for this tool in the editor. `Keymap` has the one in force.
    public var shortcutKey: Character {
        switch self {
        case .select: return "V"
        case .arrow: return "A"
        case .rectangle: return "R"
        case .ellipse: return "O"
        case .text: return "T"
        case .highlighter: return "H"
        case .redaction: return "X"
        case .crop: return "C"
        case .line: return "L"
        case .pen: return "F"
        case .step: return "N"
        case .blur: return "B"
        case .pixelate: return "P"
        case .eyedropper: return "I"
        }
    }

    /// Toolbar tooltip: the tool name with its key, if it has one. Blur and pixelate say what
    /// they are not for.
    public func tooltip(key: String) -> String {
        let name: String
        switch self {
        case .blur, .pixelate: name = "\(rawValue): can sometimes be undone, so use Redaction to hide secrets"
        default: name = rawValue
        }
        return key.isEmpty ? name : "\(name) (\(key))"
    }

    /// With the usual key.
    public var tooltip: String { tooltip(key: String(shortcutKey)) }

    /// The tool for a typed key, ignoring case. Nil for anything that is not one tool key.
    public static func tool(forKey characters: String) -> AnnotationTool? {
        let key = characters.uppercased()
        guard key.count == 1 else { return nil }
        // E is the ellipse in ShareX and in DocShot for Windows.
        if key == "E" { return .ellipse }
        return allCases.first { String($0.shortcutKey) == key }
    }
}

/// What a plain key press means in the image editor. Pure, so the key map and its guard
/// conditions can be tested without a window.
public enum EditorKeyCommand: Equatable, Sendable {
    case selectTool(AnnotationTool)
    case copyAndClose
    /// [ and ]: one step smaller or larger, for whatever the tool or selected mark calls its size.
    case changeSize(larger: Bool)
    /// An arrow key: the selected mark moves by this many image pixels, ten times as far with Shift.
    case nudge(dx: Int, dy: Int)

    public static let returnKeyCode: UInt16 = 36
    public static let keypadEnterKeyCode: UInt16 = 76
    public static let escapeKeyCode: UInt16 = 53
    public static let leftArrowKeyCode: UInt16 = 123
    public static let rightArrowKeyCode: UInt16 = 124
    public static let downArrowKeyCode: UInt16 = 125
    public static let upArrowKeyCode: UInt16 = 126

    /// The word processor keys for text size, Cmd+Shift+> and Cmd+Shift+< unless they were
    /// changed: true for larger, nil for any other key. They work while typing too, unless they
    /// were set to a key that types.
    public static func textSizeStep(_ chord: KeyChord, isEditingText: Bool, keys: Keymap) -> Bool? {
        guard !(isEditingText && chord.isTyping) else { return nil }
        switch keys.find(chord, in: .capture) {
        case .textBigger: return true
        case .textSmaller: return false
        default: return nil
        }
    }

    /// - Parameters:
    ///   - hasCommandModifiers: Command, Option or Control is held. Those chords belong to
    ///     the existing editor shortcuts (Cmd+C, Cmd+S, Cmd+Z), never to tool keys.
    ///   - characters: what the key types without Shift.
    ///   - keys: the tool and size keys, shared with the capture screen.
    ///   - isEditingText: a text field owns the keyboard, so every key is typing.
    public static func resolve(
        characters: String?,
        keyCode: UInt16,
        hasCommandModifiers: Bool,
        isEditingText: Bool,
        hasShift: Bool = false,
        keys: Keymap = .defaults
    ) -> EditorKeyCommand? {
        guard !hasCommandModifiers, !isEditingText else { return nil }
        if keyCode == returnKeyCode || keyCode == keypadEnterKeyCode {
            return .copyAndClose
        }
        let step = hasShift ? 10 : 1
        switch keyCode {
        case leftArrowKeyCode: return .nudge(dx: -step, dy: 0)
        case rightArrowKeyCode: return .nudge(dx: step, dy: 0)
        case upArrowKeyCode: return .nudge(dx: 0, dy: -step)
        case downArrowKeyCode: return .nudge(dx: 0, dy: step)
        default: break
        }
        guard let chord = KeyChord(keyCode: keyCode, character: characters, modifiers: hasShift ? .shift : []),
              let command = keys.findInEditor(chord) else { return nil }
        if let tool = command.tool { return .selectTool(tool) }
        switch command {
        case .bigger: return .changeSize(larger: true)
        case .smaller: return .changeSize(larger: false)
        default: return nil
        }
    }
}
