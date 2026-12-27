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

/// All that Wisp asks the Mac about keys: which modifiers are down, one registered key, how many keys were pressed, and what
/// else uses them. Tests put a made-up keyboard here, because a real one would listen to whoever sits at the Mac.
@MainActor
struct Keyboard {
    /// Reports modifier changes. Nil means that some may have been missed.
    var watchModifiers: (_ onChange: @escaping @MainActor (CGEventFlags?) -> Void) -> any KeyWatch
    /// Asks macOS for one key.
    var register: RegisteredKey.Registering
    /// How many keys have been pressed since the Mac started, modifiers not included. Reading it needs no permission.
    var keyPresses: () -> UInt32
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
    /// The shortcuts that are switched on in System Settings, and the ones of the system.
    var takenByMac: () -> Set<KeyStroke>

    static let mac = Keyboard(
        watchModifiers: { ModifierTap(onChange: $0) },
        register: { try CarbonKey($0, onChange: $1) },
        keyPresses: { CGEventSource.counterForEventType(.combinedSessionState, eventType: .keyDown) },
        sessionFlags: { CGEventSource.flagsState(.combinedSessionState) },
        hardwareFlags: { CGEventSource.flagsState(.hidSystemState) },
        isKeyDown: { CGEventSource.keyState(.hidSystemState, key: $0) },
        isVoiceOverOn: { NSWorkspace.shared.isVoiceOverEnabled },
        runningApps: { Set(NSWorkspace.shared.runningApplications.compactMap(\.bundleIdentifier)) },
        isGlobeKeyBusy: { isGlobeKeyBusy(setting: UserDefaults(suiteName: "com.apple.HIToolbox")?.object(forKey: "AppleFnUsageType")) },
        takenByMac: SystemShortcuts.read
    )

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
