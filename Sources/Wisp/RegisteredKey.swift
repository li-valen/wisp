import AppKit
import Carbon.HIToolbox
import os
import WispCore

/// A key that macOS hands to Wisp. It belongs to Wisp until it is given back, and no other app gets it meanwhile.
@MainActor
protocol KeyRegistration: AnyObject {
    func giveBack()
}

/// The shortcut when it has an ordinary key: reports when that key goes down and up, and nothing about any other key.
@MainActor
final class RegisteredKey: KeyWatch {
    typealias Registering = @MainActor (
        _ stroke: KeyStroke, _ onChange: @escaping @MainActor (_ isDown: Bool) -> Void
    ) throws -> any KeyRegistration

    private static let log = Logger(subsystem: "com.valen.wisp", category: "shortcut")

    private let stroke: KeyStroke
    private let register: Registering
    private let onChange: @MainActor (Bool) -> Void
    private var registration: (any KeyRegistration)?

    init(_ stroke: KeyStroke, register: @escaping Registering, onChange: @escaping @MainActor (Bool) -> Void) {
        self.stroke = stroke
        self.register = register
        self.onChange = onChange
    }

    var isRunning: Bool { registration != nil }

    /// Returns false when macOS keeps the key.
    func start() -> Bool {
        guard registration == nil else { return true }
        do {
            registration = try register(stroke) { [weak self] isDown in
                // An event can still be on its way when the key is given back.
                guard let self, self.isRunning else { return }
                self.onChange(isDown)
            }
            return true
        } catch {
            Self.log.error("The shortcut's key could not be registered: \(error.localizedDescription, privacy: .public)")
            return false
        }
    }

    func stop() {
        registration?.giveBack()
        registration = nil
    }
}

// MARK: - Carbon

/// Wisp's registered keys. Carbon calls every handler for every one of them, so each has to look for its own number.
enum HotKeyNumber: UInt32 {
    case escape = 1
    case shortcut = 2

    static let signature = OSType(0x5749_5350)  // "WISP"

    var id: EventHotKeyID { EventHotKeyID(signature: Self.signature, id: rawValue) }

    /// The key an event is about, or nil for one that is not Wisp's.
    static func of(_ event: EventRef?) -> HotKeyNumber? {
        var id = EventHotKeyID()
        let status = GetEventParameter(
            event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), nil, MemoryLayout<EventHotKeyID>.size, nil, &id
        )
        return status == noErr && id.signature == signature ? HotKeyNumber(rawValue: id.id) : nil
    }
}

/// The real registration. macOS reports the first press and the release, and leaves out the repeats.
@MainActor
final class CarbonKey: KeyRegistration {
    struct Refused: LocalizedError {
        let status: OSStatus
        var errorDescription: String? { "macOS said \(status)" }
    }

    private static let log = Logger(subsystem: "com.valen.wisp", category: "shortcut")

    private let onChange: @MainActor (Bool) -> Void
    private var key: EventHotKeyRef?
    private var handler: EventHandlerRef?

    init(_ stroke: KeyStroke, onChange: @escaping @MainActor (Bool) -> Void) throws {
        self.onChange = onChange
        try listen()
        let modifiers = stroke.modifiers.reduce(0) { $0 | $1.carbonMask }
        let status = RegisterEventHotKey(
            UInt32(stroke.code), UInt32(modifiers), HotKeyNumber.shortcut.id, GetApplicationEventTarget(), 0, &key
        )
        guard status == noErr else {
            giveBack()
            throw Refused(status: status)
        }
    }

    deinit {
        if let key { UnregisterEventHotKey(key) }
        if let handler { RemoveEventHandler(handler) }
    }

    func giveBack() {
        let statuses = [key.map(UnregisterEventHotKey), handler.map(RemoveEventHandler)].compactMap { $0 }
        if let failure = statuses.first(where: { $0 != noErr }) { Self.log.error("The key was not given back: \(failure)") }
        (key, handler) = (nil, nil)
    }

    private func listen() throws {
        let kinds = [kEventHotKeyPressed, kEventHotKeyReleased].map {
            EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32($0))
        }
        let status = InstallEventHandler(GetApplicationEventTarget(), { _, event, context in
            guard let context, HotKeyNumber.of(event) == .shortcut else { return OSStatus(eventNotHandledErr) }
            let key = Unmanaged<CarbonKey>.fromOpaque(context).takeUnretainedValue()
            let isDown = GetEventKind(event) == UInt32(kEventHotKeyPressed)
            // Carbon events arrive on the main thread. The key can be given back in here, so let this event end first.
            DispatchQueue.main.async { if key.key != nil { key.onChange(isDown) } }
            return noErr
        }, kinds.count, kinds, Unmanaged.passUnretained(self).toOpaque(), &handler)
        guard status == noErr else { throw Refused(status: status) }
    }
}
