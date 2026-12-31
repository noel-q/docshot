import CoreGraphics

/// What can be done with a screenshot from its preview card (plan section 7, C0.6). Copy and Save
/// close the card, Float leaves it up for a while, and Edit and Recapture open the capture again
/// with everything drawn on it.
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

    /// The shortcut that does it while the pointer is on the card.
    public var command: KeyCommand {
        switch self {
        case .copy: return .cardCopy
        case .save: return .cardSave
        case .edit: return .cardEdit
        case .float: return .cardFloat
        case .recapture: return .cardRecapture
        case .discard: return .cardClose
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

    /// The action a card shortcut does. Nil for any other shortcut.
    public init?(_ command: KeyCommand) {
        guard let action = Self.allCases.first(where: { $0.command == command }) else { return nil }
        self = action
    }

    /// The tooltip and the spoken name, as the buttons are icons only: what the button does, with
    /// its shortcut if it has one.
    public func help(_ keys: Keymap) -> String {
        let what: String
        switch self {
        case .copy: what = "Copy to the clipboard"
        case .save: what = "Save a PNG"
        case .edit: what = "Change the drawings"
        case .float: what = "Keep on top of other windows"
        case .recapture: what = "Choose the region again and keep your drawings"
        case .discard: what = "Close"
        }
        return keys.titled(what, command)
    }

    /// Button order, left to right.
    public static let displayOrder: [PreviewThumbnailAction] = [.copy, .save, .edit, .float, .recapture, .discard]
}

/// What a card does once an action on its screenshot has ended. It speaks only when something
/// failed or was not done, and it goes once a choice made on it has done its job.
public struct PreviewCardResult: Equatable, Sendable {
    public enum Outcome: Equatable, Sendable, CaseIterable {
        case done
        case cancelled
        case failed
    }

    /// What a card says while its screenshot is not on the clipboard, when copying is not
    /// automatic.
    public static let notCopied = "Not copied"

    public let closes: Bool
    /// Empty when there is nothing someone couldn't guess.
    public let status: String
    /// The screenshot is copied, saved or floating, so the card may go by itself.
    public let isSafe: Bool

    /// - Parameter fromCard: chosen on the card, by a click or its shortcut. An automatic copy, or
    ///   Copy or Save on the capture screen, leaves the card up for its usual time.
    public init(_ action: PreviewThumbnailAction, _ outcome: Outcome, fromCard: Bool) {
        isSafe = outcome == .done
        closes = outcome == .done && fromCard && (action == .copy || action == .save)
        switch (outcome, action) {
        case (.done, _): status = ""
        case (.cancelled, .save): status = "Not saved"
        case (.cancelled, _): status = ""
        case (.failed, .copy): status = "Couldn’t copy"
        case (.failed, .save): status = "Couldn’t save"
        case (.failed, .float): status = "Couldn’t float"
        case (.failed, .recapture): status = "Can’t recapture now"
        case (.failed, .edit), (.failed, .discard): status = ""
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
    /// Every button but Close is a square with an icon.
    public static let buttonSize: CGFloat = 36
    public static let closeButtonSize: CGFloat = 28
    public static let buttonSpacing: CGFloat = 6
    /// The line under the picture that says what went wrong. Takes no room when it is empty.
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

    /// The least width the buttons need: the squares, then Close at the far end.
    public static var buttonRowWidth: CGFloat {
        let squares = CGFloat(PreviewThumbnailAction.displayOrder.count - 1)
        return squares * (buttonSize + buttonSpacing) + closeButtonSize
    }

    public static func panelSize(imageSize: CGSize, showsStatus: Bool = false) -> CGSize {
        CGSize(
            width: max(imageSize.width, buttonRowWidth) + padding * 2,
            height: imageSize.height + buttonSize + padding * 3 + (showsStatus ? statusHeight + padding : 0)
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
