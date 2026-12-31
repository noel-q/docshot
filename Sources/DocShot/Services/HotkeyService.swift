import Foundation
import Carbon
import AppKit
import Combine

/// The subset of hotkey behaviour used to cancel a capture before any overlay exists.
@MainActor
public protocol TemporaryEscapeHandling: AnyObject {
    @discardableResult
    func registerTemporaryEscape(action: @escaping @MainActor @Sendable () -> Void) -> Bool
    func unregisterTemporaryEscape()
    var isTemporaryEscapeRegistered: Bool { get }
}

/// Owns DocShot's global shortcuts: one table keyed by `ShortcutAction`, each entry with a
/// default, an optional saved override and a handler.
public final class HotkeyService: ObservableObject, @unchecked Sendable {
    public typealias Handler = @MainActor @Sendable () -> Void

    public static let shared = HotkeyService()

    /// 'DSHT'
    fileprivate static let signature = OSType(0x44534854)

    /// Escape, registered only while a capture is pending and no overlay exists yet.
    /// The table's actions use the other identifiers; see `ShortcutAction.hotKeyID`.
    fileprivate static let temporaryEscapeID: UInt32 = 2

    /// The preview cards' keys, held only while the pointer is on one, take identifiers from
    /// here up. The one before is for asking whether a key is free.
    fileprivate static let firstCardKeyID: UInt32 = 100
    private static let trialID: UInt32 = 99

    private let store: ShortcutStore
    private var hotKeyRefs: [ShortcutAction: EventHotKeyRef] = [:]
    private var handlers: [ShortcutAction: Handler] = [:]
    private var escapeHotKeyRef: EventHotKeyRef?
    private var eventHandlerRef: EventHandlerRef?
    private var onTemporaryEscape: Handler?
    private var cardKeyRefs: [EventHotKeyRef] = []
    private var onCardKey: (@MainActor @Sendable (Int) -> Void)?

    /// The binding in force for every action, default or override.
    @Published public private(set) var bindings: [ShortcutAction: ShortcutBinding] = [:]
    /// The actions left with no shortcut on purpose.
    @Published public private(set) var cleared: Set<ShortcutAction> = []
    /// The actions whose shortcut the system refused.
    @Published public private(set) var failed: Set<ShortcutAction> = []
    /// The most recent registration failure, or nil once a registration succeeds.
    @Published public private(set) var lastError: String?

    public var registrationFailed: Bool { lastError != nil }

    /// The screenshot binding. Kept under this name for existing callers.
    public var currentPreset: ShortcutBinding { binding(for: .screenshot) }

    /// `shared` is the app's instance. A separate instance over a scratch store exists only
    /// so tests can exercise real registration without touching the saved preferences.
    init(store: ShortcutStore = ShortcutStore()) {
        self.store = store
        store.migrateLegacyIfNeeded()
        for action in ShortcutAction.allCases {
            bindings[action] = store.binding(for: action)
            if store.isCleared(action) { cleared.insert(action) }
        }
    }

    public func isCleared(_ action: ShortcutAction) -> Bool { cleared.contains(action) }

    /// The shortcut as people read it, or nothing when there isn't one.
    public func label(for action: ShortcutAction) -> String {
        isCleared(action) ? "" : binding(for: action).shortcutDisplay
    }

    /// Leaves the action with no shortcut. Its handler is kept for when it gets one again.
    public func clear(_ action: ShortcutAction) {
        if let ref = hotKeyRefs.removeValue(forKey: action) { UnregisterEventHotKey(ref) }
        store.setCleared(action)
        cleared.insert(action)
        failed.remove(action)
        removeEventHandlerIfUnused()
    }

    public func binding(for action: ShortcutAction) -> ShortcutBinding {
        bindings[action] ?? action.defaultBinding
    }

    public func isUsingDefault(_ action: ShortcutAction) -> Bool {
        !isCleared(action) && binding(for: action) == action.defaultBinding
    }

    /// Registers the action's current binding with the system and remembers the handler, so
    /// later rebinding does not need the caller to supply it again.
    @discardableResult
    public func register(_ action: ShortcutAction, handler: @escaping Handler) -> Bool {
        handlers[action] = handler
        guard action.isRegistrable, !isCleared(action) else { return false }
        return activate(binding(for: action), for: action)
    }

    /// Lets every global shortcut go, or takes them back, so one that is already in use can be
    /// pressed while choosing a new one.
    public func setPaused(_ paused: Bool) {
        if paused {
            for ref in hotKeyRefs.values { UnregisterEventHotKey(ref) }
            hotKeyRefs.removeAll()
            removeEventHandlerIfUnused()
        } else {
            for action in ShortcutAction.allCases where handlers[action] != nil && !isCleared(action) {
                activate(binding(for: action), for: action)
            }
        }
    }

    /// Rebinds an action. The new chord is saved only if the system accepts it; on failure
    /// the previous binding is put back so the action is never left without a shortcut.
    @discardableResult
    public func setBinding(_ binding: ShortcutBinding, for action: ShortcutAction) -> Bool {
        let previous = self.binding(for: action)

        if let clash = ShortcutAction.allCases.first(where: {
            $0 != action && !self.isCleared($0) && self.binding(for: $0).isSameChord(as: binding)
        }) {
            lastError = "\(binding.shortcutDisplay) is already used by \(clash.title)."
            return false
        }

        if action.isRegistrable, handlers[action] != nil {
            guard activate(binding, for: action) else {
                let failure = lastError
                if isCleared(action) { failed.remove(action) } else { activate(previous, for: action) }
                lastError = failure
                return false
            }
        }

        if binding == action.defaultBinding {
            store.clearOverride(for: action)
        } else {
            store.setOverride(binding, for: action)
        }
        bindings[action] = binding
        cleared.remove(action)
        return true
    }

    /// Puts a shortcut back after a change that failed, even if the system refuses it now as it
    /// may have before: it is still the one that was chosen.
    func restore(_ binding: ShortcutBinding, for action: ShortcutAction) {
        if binding == action.defaultBinding {
            store.clearOverride(for: action)
        } else {
            store.setOverride(binding, for: action)
        }
        bindings[action] = binding
        cleared.remove(action)
        if handlers[action] != nil { activate(binding, for: action) }
    }

    @discardableResult
    public func resetToDefault(_ action: ShortcutAction) -> Bool {
        setBinding(action.defaultBinding, for: action)
    }

    public func unregister(_ action: ShortcutAction) {
        if let ref = hotKeyRefs.removeValue(forKey: action) {
            UnregisterEventHotKey(ref)
        }
        handlers[action] = nil
        removeEventHandlerIfUnused()
    }

    @discardableResult
    private func activate(_ binding: ShortcutBinding, for action: ShortcutAction) -> Bool {
        if let ref = hotKeyRefs.removeValue(forKey: action) {
            UnregisterEventHotKey(ref)
        }

        guard installEventHandlerIfNeeded() else {
            lastError = lastError ?? "Failed to install Carbon event handler."
            return false
        }

        let hotKeyID = EventHotKeyID(signature: HotkeyService.signature, id: action.hotKeyID)
        var ref: EventHotKeyRef?
        let status = RegisterEventHotKey(
            binding.keyCode,
            binding.modifiers,
            hotKeyID,
            GetApplicationEventTarget(),
            0,
            &ref
        )

        guard status == noErr, let ref else {
            lastError = "\(action.title) shortcut \(binding.shortcutDisplay) failed to register (OSStatus \(status)). Key combo may be in use."
            failed.insert(action)
            removeEventHandlerIfUnused()
            return false
        }

        hotKeyRefs[action] = ref
        failed.remove(action)
        lastError = nil
        return true
    }

    /// Installs the shared Carbon handler once. Every table action and the temporary Escape
    /// registration dispatch through it, so none can tear down another's delivery.
    private func installEventHandlerIfNeeded() -> Bool {
        if eventHandlerRef != nil { return true }

        var eventType = EventTypeSpec()
        eventType.eventClass = OSType(kEventClassKeyboard)
        eventType.eventKind = UInt32(kEventHotKeyPressed)

        let selfPtr = Unmanaged.passUnretained(self).toOpaque()

        let handlerStatus = InstallEventHandler(
            GetApplicationEventTarget(),
            { (_, event, userData) -> OSStatus in
                guard let userData = userData, let event = event else { return noErr }
                var hotKeyID = EventHotKeyID()
                let status = GetEventParameter(
                    event,
                    EventParamName(kEventParamDirectObject),
                    EventParamType(typeEventHotKeyID),
                    nil,
                    MemoryLayout<EventHotKeyID>.size,
                    nil,
                    &hotKeyID
                )
                guard status == noErr, hotKeyID.signature == HotkeyService.signature else { return noErr }

                let service = Unmanaged<HotkeyService>.fromOpaque(userData).takeUnretainedValue()
                let identifier = hotKeyID.id
                Task { @MainActor in
                    if identifier == HotkeyService.temporaryEscapeID {
                        service.onTemporaryEscape?()
                    } else if identifier >= HotkeyService.firstCardKeyID {
                        service.onCardKey?(Int(identifier - HotkeyService.firstCardKeyID))
                    } else if let action = ShortcutAction.allCases.first(where: { $0.hotKeyID == identifier }) {
                        service.handlers[action]?()
                    }
                }
                return noErr
            },
            1,
            &eventType,
            selfPtr,
            &eventHandlerRef
        )

        if handlerStatus != noErr {
            self.eventHandlerRef = nil
            self.lastError = "Failed to install Carbon event handler (OSStatus \(handlerStatus))."
            return false
        }

        return true
    }

    /// Removes the shared handler only once nothing is registered through it.
    private func removeEventHandlerIfUnused() {
        guard hotKeyRefs.isEmpty, escapeHotKeyRef == nil, cardKeyRefs.isEmpty,
              let handler = eventHandlerRef else { return }
        RemoveEventHandler(handler)
        eventHandlerRef = nil
    }

    deinit {
        if let ref = escapeHotKeyRef {
            UnregisterEventHotKey(ref)
            escapeHotKeyRef = nil
        }
        for ref in hotKeyRefs.values + cardKeyRefs {
            UnregisterEventHotKey(ref)
        }
        hotKeyRefs.removeAll()
        cardKeyRefs.removeAll()
        removeEventHandlerIfUnused()
    }
}

// MARK: - Preview card keys

extension HotkeyService {
    /// Takes these keys from every app until the next call, and nothing else: the app in use
    /// keeps the keyboard. Call it with none to let them go.
    /// - Parameters:
    ///   - keys: each key with a number of its own, which `pressed` gets back.
    public func holdCardKeys(
        _ keys: [(number: Int, binding: ShortcutBinding)], pressed: @escaping @MainActor @Sendable (Int) -> Void
    ) {
        for ref in cardKeyRefs { UnregisterEventHotKey(ref) }
        cardKeyRefs = []
        onCardKey = keys.isEmpty ? nil : pressed
        guard !keys.isEmpty, installEventHandlerIfNeeded() else { return removeEventHandlerIfUnused() }
        for key in keys {
            if let ref = register(key.binding, id: Self.firstCardKeyID + UInt32(key.number)) { cardKeyRefs.append(ref) }
        }
        removeEventHandlerIfUnused()
    }

    /// Whether the system would give DocShot this shortcut now.
    @MainActor
    public func isFree(_ chord: KeyChord) -> Bool {
        guard let keyCode = KeyLayout.keyCode(for: chord) else { return true }
        guard let ref = register(ShortcutBinding(chord: chord, keyCode: keyCode), id: Self.trialID) else { return false }
        UnregisterEventHotKey(ref)
        return true
    }

    private func register(_ binding: ShortcutBinding, id: UInt32) -> EventHotKeyRef? {
        var ref: EventHotKeyRef?
        let status = RegisterEventHotKey(
            binding.keyCode, binding.modifiers, EventHotKeyID(signature: Self.signature, id: id), GetApplicationEventTarget(), 0, &ref
        )
        return status == noErr ? ref : nil
    }
}

// MARK: - Temporary Escape

extension HotkeyService: TemporaryEscapeHandling {

    public var isTemporaryEscapeRegistered: Bool {
        escapeHotKeyRef != nil
    }

    /// Registers Escape system-wide for the short interval between starting a capture and the
    /// selection overlay appearing. Without it, Escape reaches whichever app is frontmost,
    /// because DocShot has no window to receive key events yet.
    ///
    /// This deliberately intercepts Escape for every application, so it must be released on
    /// every completion, cancellation, and error path. It never disturbs the user's capture
    /// shortcut: the two registrations use separate hotkey IDs and share one event handler.
    @discardableResult
    public func registerTemporaryEscape(action: @escaping @MainActor @Sendable () -> Void) -> Bool {
        unregisterTemporaryEscape()

        guard installEventHandlerIfNeeded() else { return false }

        self.onTemporaryEscape = action

        var hotKeyID = EventHotKeyID()
        hotKeyID.signature = HotkeyService.signature
        hotKeyID.id = HotkeyService.temporaryEscapeID

        let status = RegisterEventHotKey(
            UInt32(kVK_Escape),
            0,
            hotKeyID,
            GetApplicationEventTarget(),
            0,
            &escapeHotKeyRef
        )

        if status != noErr {
            self.escapeHotKeyRef = nil
            self.onTemporaryEscape = nil
            removeEventHandlerIfUnused()
            return false
        }

        return true
    }

    /// Safe to call repeatedly and from any path, including when nothing is registered.
    public func unregisterTemporaryEscape() {
        if let ref = escapeHotKeyRef {
            UnregisterEventHotKey(ref)
            escapeHotKeyRef = nil
        }
        onTemporaryEscape = nil
        removeEventHandlerIfUnused()
    }
}
