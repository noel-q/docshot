import CoreGraphics

/// What can be done with a screenshot from its preview card (plan section 7, C0.6). Copy, Save
/// and Float leave the card up for a while; Edit and Recapture open the capture again, with
/// everything drawn on it.
public enum PreviewThumbnailAction: Equatable, Sendable, CaseIterable {
    case copy
    case save
    case edit
    case float
    case recapture
    case discard

    public var title: String {
        switch self {
        case .copy: return "Copy"
        case .save: return "Save"
        case .edit: return "Edit"
        case .float: return "Float"
        case .recapture: return "Recapture"
        case .discard: return "Close"
        }
    }

    /// The key shown on the button and in its tooltip, matching `PreviewThumbnailKeyCommand`
    /// (Quiet: every action shows its key where it lives).
    public var keyHint: String {
        switch self {
        case .copy: return "↵"
        case .save: return "⌘S"
        case .edit: return "⌘E"
        case .float: return "⌘F"
        case .recapture: return "⌘R"
        case .discard: return "esc"
        }
    }

    public var symbolName: String {
        switch self {
        case .copy: return "doc.on.doc"
        case .save: return "square.and.arrow.down"
        case .edit: return "pencil"
        case .float: return "pip.enter"
        case .recapture: return "viewfinder"
        case .discard: return "xmark"
        }
    }

    /// The tooltip: what the button does, with its key.
    public var help: String {
        switch self {
        case .copy: return "Copy to the clipboard (Return or \u{2318}C)"
        case .save: return "Save a PNG (\(keyHint))"
        case .edit: return "Change the drawings (\(keyHint))"
        case .float: return "Keep on top of other windows (\(keyHint))"
        case .recapture: return "Choose the region again and keep your drawings (\(keyHint))"
        case .discard: return "Close (\(keyHint))"
        }
    }

    /// Button order, left to right.
    public static let displayOrder: [PreviewThumbnailAction] = [.copy, .save, .edit, .float, .recapture, .discard]
}

/// Keys a card answers while it has keyboard focus: Return and Cmd+C copy, Cmd+S saves, Cmd+E
/// edits, Cmd+F floats, Cmd+R chooses the region again, Escape closes. Anything else is passed
/// on untouched.
public enum PreviewThumbnailKeyCommand {
    public static let returnKeyCode: UInt16 = 36
    public static let keypadEnterKeyCode: UInt16 = 76
    public static let escapeKeyCode: UInt16 = 53

    /// - Parameters:
    ///   - hasCommand: Command is held.
    ///   - hasOtherModifiers: Option, Control or Shift is held. Any of these turns the key into
    ///     something the thumbnail does not handle, so a chord such as Shift+Cmd+S is passed on.
    public static func resolve(
        characters: String?,
        keyCode: UInt16,
        hasCommand: Bool,
        hasOtherModifiers: Bool
    ) -> PreviewThumbnailAction? {
        guard !hasOtherModifiers else { return nil }

        if !hasCommand {
            switch keyCode {
            case returnKeyCode, keypadEnterKeyCode: return .copy
            case escapeKeyCode: return .discard
            default: return nil
            }
        }

        switch characters?.lowercased() {
        case "c": return .copy
        case "s": return .save
        case "e": return .edit
        case "f": return .float
        case "r": return .recapture
        default: return nil
        }
    }
}

/// Where the thumbnail panel sits and how big it is. Pure geometry so it can be tested
/// without a screen.
public enum PreviewThumbnailLayout {
    /// The largest box the image is scaled into, in points.
    public static let maxImageSize = CGSize(width: 240, height: 150)
    /// Quiet `space-3`.
    public static let padding: CGFloat = 12
    /// Tall enough for an icon with its key under it.
    public static let buttonRowHeight: CGFloat = 40
    /// The accent Copy button, labelled with its key.
    public static let copyButtonWidth: CGFloat = 84
    /// Every other button: icon over key.
    public static let buttonWidth: CGFloat = 44
    public static let buttonSpacing: CGFloat = 4
    /// The line under the picture that says where the screenshot has gone.
    public static let statusHeight: CGFloat = 16
    /// Gap between two cards.
    public static let cardSpacing: CGFloat = 12
    /// Gap between the panel and the edges of the visible frame.
    public static let screenMargin: CGFloat = 16

    /// The image scaled to fit `maxImageSize`, keeping its aspect ratio. Never upscales and
    /// never returns a side smaller than one point.
    public static func imageSize(forPixelSize pixelSize: CGSize, backingScale: CGFloat) -> CGSize {
        let scale = max(backingScale, 1)
        let pointSize = CGSize(
            width: max(pixelSize.width, 1) / scale,
            height: max(pixelSize.height, 1) / scale
        )
        let fit = min(
            maxImageSize.width / pointSize.width,
            maxImageSize.height / pointSize.height,
            1
        )
        return CGSize(
            width: max((pointSize.width * fit).rounded(), 1),
            height: max((pointSize.height * fit).rounded(), 1)
        )
    }

    /// The width the buttons need: Copy, a flexible gap, then the icon buttons, with
    /// `buttonSpacing` between each of those children.
    public static var buttonRowWidth: CGFloat {
        let others = CGFloat(PreviewThumbnailAction.displayOrder.count - 1)
        return copyButtonWidth + others * buttonWidth + (others + 1) * buttonSpacing
    }

    public static func panelSize(imageSize: CGSize) -> CGSize {
        CGSize(
            width: max(imageSize.width, buttonRowWidth) + padding * 2,
            height: imageSize.height + statusHeight + buttonRowHeight + padding * 4
        )
    }

    /// A lone card's frame in Cocoa screen coordinates: bottom-right of `visibleFrame`, which
    /// already excludes the Dock and the menu bar.
    public static func panelFrame(imageSize: CGSize, visibleFrame: CGRect) -> CGRect {
        stackedFrames(sizes: [panelSize(imageSize: imageSize)], visibleFrame: visibleFrame)[0]
    }

    /// Every card's frame, given their sizes oldest first: the newest in the bottom-right corner
    /// and older ones above it, then in further columns to the left. When the screen is full the
    /// oldest stay in the last column, one over another.
    public static func stackedFrames(sizes: [CGSize], visibleFrame: CGRect) -> [CGRect] {
        var frames: [CGRect] = []
        var right = visibleFrame.maxX - screenMargin
        var bottom = visibleFrame.minY + screenMargin
        var columnWidth: CGFloat = 0
        for size in sizes.reversed() {
            if columnWidth > 0, bottom + size.height > visibleFrame.maxY {
                let next = right - columnWidth - cardSpacing
                if next - size.width >= visibleFrame.minX { right = next }
                bottom = visibleFrame.minY + screenMargin
                columnWidth = 0
            }
            frames.append(CGRect(x: right - size.width, y: bottom, width: size.width, height: size.height))
            bottom += size.height + cardSpacing
            columnWidth = max(columnWidth, size.width)
        }
        return frames.reversed()
    }
}

/// When a card leaves by itself.
public enum PreviewCardTimer {
    /// How long until the card goes, or nil when it stays. A card goes only once the screenshot
    /// is safe somewhere (copied, saved, floating or in Captures), and never while someone is
    /// using it.
    public static func delay(isSafe: Bool, isInUse: Bool, settings: CaptureSettings) -> Int? {
        isSafe && !isInUse && !settings.cardStays ? settings.cardSeconds : nil
    }
}
