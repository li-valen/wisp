// The checks around the tap come from Freefall's InputTap.swift (MIT, see THIRD_PARTY.md).
import ApplicationServices
import WispHandsCore

/// Notices when the user wants Wisp to stop, and tells `PersonWatch` when they did something. It listens only while a task acts, changes
/// nothing, and compares keys only with Esc and with those that can change apps: Return, the function keys, and anything with Command, Control or
/// Option. Moves of the mouse do not pass through it, and nothing that the mouse does stops a task: they go on with their own work meanwhile.
/// While macOS protects typing, as in a password field, it does not get to see Esc. Then only Stop in the panel is sure.
@MainActor
public final class StopWatcher: StopWatching {
    private let isAllowed: () -> Bool
    private let person: PersonWatch?
    private var tap: CFMachPort?
    private var rule = StopRule()
    private var onStop: ((StopReason) -> Void)?

    /// `isAllowed` must not make macOS ask the user.
    init(isAllowed: @escaping () -> Bool, person: PersonWatch? = nil) {
        self.isAllowed = isAllowed
        self.person = person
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
        person?.listens(true)
    }

    public func stop() {
        onStop = nil
        person?.listens(false)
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
        guard event.getIntegerValueField(.eventSourceUserData) != HandsEventTag.value else { return }
        notePerson(type, event)
        guard type == .keyDown, event.getIntegerValueField(.keyboardEventKeycode) == Int64(NamedKey.escape.code),
              event.getIntegerValueField(.keyboardEventAutorepeat) == 0 else { return }
        let (next, isStop) = rule.pressingEscape(at: time)
        rule = next
        if isStop { onStop?(.escape) }
    }

    /// Only when, and whether it can have changed the app in front or the desktop: a click, Return, a function key, or a key with Command, Control or
    /// Option. cmd+tab ends when Command comes up, and some have such a switch on Option.
    private func notePerson(_ type: CGEventType, _ event: CGEvent) {
        let code = event.getIntegerValueField(.keyboardEventKeycode)
        switch type {
        case .keyDown: person?.hears(.key, maySwitch: !event.flags.isDisjoint(with: Self.switching) || Self.switchingKeys.contains(code))
        case .flagsChanged: person?.hears(.modifier, maySwitch: Self.modifierKeys.contains(code))
        case .leftMouseDown, .rightMouseDown, .otherMouseDown: person?.hears(.click, maySwitch: true)
        case .scrollWheel: if Self.isScroll(event) { person?.hears(.scroll) }
        default: break
        }
    }

    private static let switching: CGEventFlags = [.maskCommand, .maskControl, .maskAlternate]
    /// Return and Enter, F1 to F20, Mission Control and Launchpad.
    private static let switchingKeys: Set<Int64> = [
        36, 76, 122, 120, 99, 118, 96, 97, 98, 100, 101, 109, 103, 111, 105, 107, 113, 106, 64, 79, 80, 90, 160, 131,
    ]
    /// Command, Option and Control, left and right.
    private static let modifierKeys: Set<Int64> = [54, 55, 58, 61, 59, 62]

    /// For tests: listens to `handle` without a tap.
    func listen(_ onStop: @escaping (StopReason) -> Void) {
        self.onStop = onStop
    }

    private static let mask: CGEventMask = [
        CGEventType.keyDown, .flagsChanged, .leftMouseDown, .rightMouseDown, .otherMouseDown, .scrollWheel,
    ].reduce(0) { $0 | 1 << $1.rawValue }

    /// Not the glide after letting go of a trackpad, and not two fingers that only rest on it: that scrolls by nothing.
    private static func isScroll(_ event: CGEvent) -> Bool {
        let deltas: [CGEventField] = [.scrollWheelEventPointDeltaAxis1, .scrollWheelEventPointDeltaAxis2]
        return event.getIntegerValueField(.scrollWheelEventMomentumPhase) == 0
            && deltas.contains { event.getIntegerValueField($0) != 0 }
    }
}
