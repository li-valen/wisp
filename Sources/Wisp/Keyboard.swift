import AppKit
import Carbon.HIToolbox
import WispCore

/// Something macOS reports to Wisp until it is stopped.
@MainActor
protocol KeyWatch: AnyObject {
    var isRunning: Bool { get }
    /// Returns false when macOS does not allow it. Never prompts, and changes nothing while it is running.
    func start() -> Bool
    func stop()
}

/// All that Wisp asks the Mac about keys: which modifiers are down, one registered key, how many keys and clicks there were,
/// and what else uses them. Tests put a made-up keyboard here, because a real one would listen to whoever sits at the Mac.
@MainActor
struct Keyboard {
    /// Reports modifier changes. Nil means that some may have been missed.
    var watchModifiers: (_ onChange: @escaping @MainActor (CGEventFlags?) -> Void) -> any KeyWatch
    /// Asks macOS for one key.
    var register: RegisteredKey.Registering
    /// How many keys have been pressed since the Mac started, modifiers not included. Reading it needs no permission.
    var keyPresses: () -> UInt32
    /// The same without what apps type, Wisp included. Otherwise the keys that are held to stop Wisp while it types would count as another
    /// app's shortcut, and what was said would be thrown away.
    var keyPressesByHand: () -> UInt32
    /// How many times the mouse was clicked and how far it was dragged, as one number that only ever goes up. Scrolling is not
    /// in it, because a page rolls on by itself after a flick, and then the shortcut would not work for a while.
    var mouseUse: () -> UInt32
    /// The modifiers that are down, as this session sees them and as the keyboard does. Both may leave out the sides.
    var sessionFlags: () -> CGEventFlags
    var hardwareFlags: () -> CGEventFlags
    /// Only ever asked about the registered key.
    var isKeyDown: (UInt16) -> Bool
    var now: () -> ContinuousClock.Instant = { .now }
    var isVoiceOverOn: () -> Bool
    /// The bundle ids of the apps that are running.
    var runningApps: () -> Set<String>
    /// Whether macOS does something of its own when the Globe key is pressed.
    var isGlobeKeyBusy: () -> Bool
    /// Whether F1 to F12 change the brightness and the like on Apple's keyboards, unless Fn is held.
    var isFnNeededForF1: () -> Bool
    /// Shows the page of System Settings where the Globe key gets its job. Returns false when it did not open.
    var openSettings: () -> Bool
    /// The shortcuts that are switched on in System Settings, and the ones of the system.
    var takenByMac: () -> Set<KeyStroke>

    static let mac = Keyboard(
        watchModifiers: { ModifierTap(onChange: $0) },
        register: { try CarbonKey($0, onChange: $1) },
        keyPresses: { CGEventSource.counterForEventType(.combinedSessionState, eventType: .keyDown) },
        keyPressesByHand: { CGEventSource.counterForEventType(.hidSystemState, eventType: .keyDown) },
        // The hardware's own count, so that a click which an app makes does not look like one of the user.
        mouseUse: { mouseEvents.reduce(0) { $0 &+ CGEventSource.counterForEventType(.hidSystemState, eventType: $1) } },
        sessionFlags: { CGEventSource.flagsState(.combinedSessionState) },
        hardwareFlags: { CGEventSource.flagsState(.hidSystemState) },
        isKeyDown: { CGEventSource.keyState(.hidSystemState, key: $0) },
        isVoiceOverOn: { NSWorkspace.shared.isVoiceOverEnabled },
        runningApps: { Set(NSWorkspace.shared.runningApplications.compactMap(\.bundleIdentifier)) },
        isGlobeKeyBusy: { isGlobeKeyBusy(setting: UserDefaults(suiteName: "com.apple.HIToolbox")?.object(forKey: "AppleFnUsageType")) },
        isFnNeededForF1: { !UserDefaults.standard.bool(forKey: "com.apple.keyboard.fnState") },
        openSettings: { URL(string: "x-apple.systempreferences:com.apple.Keyboard-Settings.extension").map(NSWorkspace.shared.open) ?? false },
        takenByMac: SystemShortcuts.read
    )

    private static let mouseEvents: [CGEventType] = [
        .leftMouseDown, .rightMouseDown, .otherMouseDown, .leftMouseDragged, .rightMouseDragged, .otherMouseDragged,
    ]

    /// "Do Nothing" is saved as 0. Until the user chooses, macOS picks a job for the key.
    static func isGlobeKeyBusy(setting: Any?) -> Bool { (setting as? Int) != 0 }
}

/// The keyboard shortcuts of macOS itself.
enum SystemShortcuts {
    /// Empty when macOS does not tell. Registering such a key then fails or does nothing, and the user picks another.
    static func read() -> Set<KeyStroke> {
        var list: Unmanaged<CFArray>?
        guard CopySymbolicHotKeys(&list) == noErr, let entries = list?.takeRetainedValue() as? [[String: Any]] else { return [] }
        return Set(entries.compactMap(stroke))
    }

    static func stroke(from entry: [String: Any]) -> KeyStroke? {
        guard entry[kHISymbolicHotKeyEnabled as String] as? Bool == true,
              let code = entry[kHISymbolicHotKeyCode as String] as? Int, (0..<128).contains(code),
              let modifiers = entry[kHISymbolicHotKeyModifiers as String] as? Int else { return nil }
        return KeyStroke(code: UInt16(code), modifiers: Set(ModifierKey.allCases.filter { modifiers & $0.carbonMask != 0 }))
    }
}

extension ModifierKey {
    /// The same key in the numbers that Carbon uses.
    var carbonMask: Int {
        switch self {
        case .function: return kEventKeyModifierFnMask
        case .control: return controlKey
        case .option: return optionKey
        case .shift: return shiftKey
        case .command: return cmdKey
        }
    }
}
