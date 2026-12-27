// The checks around the tap come from Freefall's InputTap.swift (MIT, see THIRD_PARTY.md).
import ApplicationServices
import WispHandsCore

/// Notices when the user wants Wisp to stop. It listens only while a task acts, changes nothing, and looks at no key but Esc.
/// Moving the mouse is no reason to stop, except while Wisp drags something: they go on with their own work meanwhile.
/// While macOS protects typing, as in a password field, it does not get to see Esc either; the mouse works always.
@MainActor
public final class StopWatcher: StopWatching {
    private let isAllowed: () -> Bool
    private var tap: CFMachPort?
    private var rule = StopRule()
    /// Whether Wisp holds a mouse button, as in a drag. Only then does the user's moving pointer get in its way.
    private var isHoldingButton = false
    private var onStop: ((StopReason) -> Void)?

    public convenience init() {
        self.init(isAllowed: AXIsProcessTrusted)
    }

    /// `isAllowed` must not make macOS ask the user.
    init(isAllowed: @escaping () -> Bool) {
        self.isAllowed = isAllowed
    }

    /// Throws `AccessError.notAllowed` when macOS does not let Wisp listen.
    public func start(_ onStop: @escaping @MainActor (StopReason) -> Void) throws {
        stop()
        // Making a tap without permission would bring up a question from macOS, so this comes first.
        guard isAllowed() else { throw AccessError.notAllowed }
        let me = Unmanaged.passRetained(self)
        guard let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap, place: .headInsertEventTap, options: .listenOnly, eventsOfInterest: Self.mask,
            callback: { _, type, event, me in
                if let me {
                    let watcher = Unmanaged<StopWatcher>.fromOpaque(me).takeUnretainedValue()
                    MainActor.assumeIsolated { watcher.receive(type, event) }
                }
                return Unmanaged.passUnretained(event)
            }, userInfo: me.toOpaque()
        ) else {
            me.release()
            throw AccessError.notAllowed
        }
        self.tap = tap
        self.onStop = onStop
        rule = StopRule()
        isHoldingButton = false
        // macOS may hand out a tap that stays off. It would hear nothing.
        guard let source = CFMachPortCreateRunLoopSource(nil, tap, 0) else {
            stop()
            throw AccessError.notAllowed
        }
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        guard turnOn(tap) else {
            stop()
            throw AccessError.notAllowed
        }
    }

    public func stop() {
        onStop = nil
        guard let tap else { return }
        self.tap = nil
        CFMachPortInvalidate(tap)  // also removes it from the run loop
        Unmanaged.passUnretained(self).release()  // the tap's own hold on this object, from `start`
    }

    private func turnOn(_ tap: CFMachPort) -> Bool {
        CGEvent.tapEnable(tap: tap, enable: true)
        return CGEvent.tapIsEnabled(tap: tap)
    }

    private func receive(_ type: CGEventType, _ event: CGEvent) {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            // If it cannot be turned on again, the user has no way left to stop Wisp.
            if let tap, !turnOn(tap) { onStop?(.app) }
            return
        }
        handle(type, event, at: ProcessInfo.processInfo.systemUptime)
    }

    /// The part of `receive` that tests can feed.
    func handle(_ type: CGEventType, _ event: CGEvent, at time: Double) {
        guard event.getIntegerValueField(.eventSourceUserData) != HandsEventTag.value else { return noteOwn(type) }
        guard let kind = Self.kind(of: type, event) else { return }
        if case .moved = kind, !isHoldingButton { return }
        let (next, reason) = rule.seeing(SeenInput(kind, at: time))
        rule = next
        if let reason { onStop?(reason) }
    }

    private func noteOwn(_ type: CGEventType) {
        switch type {
        case .leftMouseDown, .rightMouseDown: isHoldingButton = true
        case .leftMouseUp, .rightMouseUp: isHoldingButton = false
        default: break
        }
    }

    /// For tests: listens to `handle` without a tap.
    func listen(_ onStop: @escaping (StopReason) -> Void) {
        self.onStop = onStop
    }

    private static let mask: CGEventMask = [
        CGEventType.keyDown, .leftMouseDown, .rightMouseDown, .otherMouseDown, .leftMouseUp, .rightMouseUp, .mouseMoved,
        .leftMouseDragged, .rightMouseDragged, .otherMouseDragged, .scrollWheel,
    ].reduce(0) { $0 | 1 << $1.rawValue }

    static func kind(of type: CGEventType, _ event: CGEvent) -> SeenInput.Kind? {
        switch type {
        case .keyDown:
            let isEscape = event.getIntegerValueField(.keyboardEventKeycode) == Int64(NamedKey.escape.code)
            let isHeld = event.getIntegerValueField(.keyboardEventAutorepeat) != 0
            return isEscape && !isHeld ? .escape : nil
        case .leftMouseDown, .rightMouseDown, .otherMouseDown: return .button
        case .mouseMoved, .leftMouseDragged, .rightMouseDragged, .otherMouseDragged:
            let way = [CGEventField.mouseEventDeltaX, .mouseEventDeltaY].map { event.getDoubleValueField($0) }
            return .moved(by: CGVector(dx: way[0], dy: way[1]))
        case .scrollWheel: return isScroll(event) ? .scrolled : nil
        default: return nil
        }
    }

    /// Not the glide after letting go of a trackpad, and not two fingers that only rest on it: that scrolls by nothing.
    private static func isScroll(_ event: CGEvent) -> Bool {
        let deltas: [CGEventField] = [.scrollWheelEventPointDeltaAxis1, .scrollWheelEventPointDeltaAxis2]
        return event.getIntegerValueField(.scrollWheelEventMomentumPhase) == 0
            && deltas.contains { event.getIntegerValueField($0) != 0 }
    }
}
