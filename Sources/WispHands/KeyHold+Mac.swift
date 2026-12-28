import ApplicationServices
import Carbon.HIToolbox

extension KeyHold.Mac {
    static let live = KeyHold.Mac(
        tap: { open($0) }, isProtected: { IsSecureEventInputEnabled() }, deliver: { $0.postToPid($1) }, click: click, now: { .now }, after: alarm
    )
    /// The window server hands it on, and letters that go straight to the app could overtake it.
    private static let click: @Sendable (CGEvent) -> Void = { event in
        event.post(tap: .cgSessionEventTap)
        if [.leftMouseUp, .rightMouseUp, .otherMouseUp].contains(event.type) { Thread.sleep(forTimeInterval: afterClick) }
    }
    private static let afterClick = 0.03
    /// Refuses, so that nothing is ever held back.
    static let none = KeyHold.Mac(tap: { _ in nil }, isProtected: { false }, deliver: { _, _ in }, click: { _ in }, now: { .now }, after: { _, _ in })

    /// Strict, or macOS could let it ring a tenth later. On a queue of its own, which gets a thread also when all of Swift's are busy.
    static let alarm: @Sendable (Duration, @escaping @Sendable () -> Void) -> Void = { wait, ring in
        let timer = DispatchSource.makeTimerSource(flags: .strict, queue: DispatchQueue(label: "wisp.hands.hold", qos: .userInteractive))
        timer.schedule(deadline: .now() + wait / .seconds(1), leeway: .nanoseconds(0))
        timer.setEventHandler {
            timer.cancel()  // which also lets go of the timer: until then it holds on to itself
            ring()
        }
        timer.resume()
    }

    private static let types: [CGEventType] = [
        .keyDown, .keyUp, .leftMouseDown, .leftMouseUp, .rightMouseDown, .rightMouseUp, .otherMouseDown, .otherMouseUp,
    ]

    /// At the end of the row, so that `StopWatcher` still hears Esc first. On a thread of its own: no key of theirs may ever wait for Wisp's
    /// main thread. Never without the permission, or macOS would ask for it.
    static func open(_ keeps: @escaping KeyHold.Keeps) -> (@Sendable () -> Void)? {
        guard AXIsProcessTrusted() else { return nil }
        return open(keeps) { mask, callback, info in
            CGEvent.tapCreate(
                tap: .cgSessionEventTap, place: .tailAppendEventTap, options: .defaultTap, eventsOfInterest: mask, callback: callback, userInfo: info
            )
        }
    }

    private final class Asked: Sendable {
        let keeps: KeyHold.Keeps
        init(_ keeps: @escaping KeyHold.Keeps) { self.keeps = keeps }
    }

    static func open(
        _ keeps: @escaping KeyHold.Keeps, with create: (CGEventMask, CGEventTapCallBack, UnsafeMutableRawPointer) -> CFMachPort?
    ) -> (@Sendable () -> Void)? {
        let asked = Unmanaged.passRetained(Asked(keeps))
        let tap = create(types.reduce(0) { $0 | 1 << $1.rawValue }, { _, type, event, asked in
            let keeps = asked.map { Unmanaged<Asked>.fromOpaque($0).takeUnretainedValue().keeps }
            return keeps?(type, event) == true ? nil : Unmanaged.passUnretained(event)
        }, asked.toOpaque())
        guard let tap, let source = CFMachPortCreateRunLoopSource(nil, tap, 0), CGEvent.tapIsEnabled(tap: tap) else {
            if let tap { CFMachPortInvalidate(tap) }
            asked.release()
            return nil
        }
        let thread = Thread {
            CFRunLoopAddSource(CFRunLoopGetCurrent(), source, .commonModes)
            // Looks now and then whether it is over, because nothing wakes it then.
            while CFMachPortIsValid(tap) { CFRunLoopRunInMode(.defaultMode, 0.1, false) }
            asked.release()
        }
        thread.qualityOfService = .userInteractive
        thread.start()
        return { CFMachPortInvalidate(tap) }
    }
}
