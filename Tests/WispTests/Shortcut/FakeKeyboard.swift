import CoreGraphics
import WispCore
@testable import Wisp

/// A keyboard that nobody types on. No tap is made and no key registered, and it counts what Wisp asks for.
@MainActor
final class FakeKeyboard {
    var time = ContinuousClock.now
    var flags: CGEventFlags = []
    var keyPresses: UInt32 = 0
    /// How many of them an app made.
    var typedByApps: UInt32 = 0
    var mouseUse: UInt32 = 0
    var isKeyDown = false
    var isListeningAllowed = true
    var isVoiceOverOn = false
    var isGlobeKeyBusy = false
    var isFnNeededForF1 = false
    var doSettingsOpen = true
    var runningApps: Set<String> = []
    var takenByMac: Set<KeyStroke> = [KeyStroke(code: 49, modifiers: [.command])]
    /// Keys that macOS keeps although it does not say so.
    var kept: Set<UInt16> = []

    private(set) var registered: [KeyStroke] = []
    private(set) var givenBack = 0
    private(set) var tapsStarted = 0
    private(set) var settingsOpened = 0
    private(set) var tap: Tap?
    private var key: Key?

    var isTapRunning: Bool { tap?.isRunning ?? false }
    var isKeyRegistered: Bool { registered.count > givenBack }

    var keyboard: Keyboard {
        Keyboard(
            watchModifiers: { [unowned self] onChange in
                let made = Tap(self, onChange)
                tap = made
                return made
            },
            register: { [unowned self] stroke, onChange in
                if kept.contains(stroke.code) { throw CarbonKey.Refused(status: -9878) }
                registered.append(stroke)
                let made = Key(self, onChange)
                key = made
                return made
            },
            keyPresses: { [unowned self] in keyPresses },
            keyPressesByHand: { [unowned self] in keyPresses - typedByApps },
            mouseUse: { [unowned self] in mouseUse },
            // The system leaves out the sides here.
            sessionFlags: { [unowned self] in Self.withoutSides(flags) },
            hardwareFlags: { [unowned self] in Self.withoutSides(flags) },
            isKeyDown: { [unowned self] _ in isKeyDown },
            now: { [unowned self] in time },
            isVoiceOverOn: { [unowned self] in isVoiceOverOn },
            runningApps: { [unowned self] in runningApps },
            isGlobeKeyBusy: { [unowned self] in isGlobeKeyBusy },
            isFnNeededForF1: { [unowned self] in isFnNeededForF1 },
            openSettings: { [unowned self] in settingsOpened += 1; return doSettingsOpen },
            takenByMac: { [unowned self] in takenByMac }
        )
    }

    // MARK: Playing

    enum Move {
        /// These modifiers are down now.
        case hold(CGEventFlags)
        /// Another key, which the tap does not report.
        case type
        /// Wisp or another app types.
        case typedByApp
        /// A mouse button goes down, or the mouse moves while one is.
        case click
        /// The registered key.
        case keyDown, keyUp
        case wait(Int)
    }

    /// Plays the moves, and lets the hotkey look at the keyboard after each wait, as its timer would.
    func play(_ moves: [Move], on hotkey: Hotkey) {
        for move in moves {
            switch move {
            case .hold(let next): flags = next; tap?.report(next)
            case .type: keyPresses += 1
            case .typedByApp: (keyPresses, typedByApps) = (keyPresses + 1, typedByApps + 1)
            case .click: mouseUse += 1
            case .keyDown: keyPresses += 1; isKeyDown = true; key?.report(true)
            case .keyUp: isKeyDown = false; key?.report(false)
            case .wait(let milliseconds): time += .milliseconds(milliseconds); hotkey.checkHold()
            }
        }
    }

    private static func withoutSides(_ flags: CGEventFlags) -> CGEventFlags {
        flags.intersection([.maskControl, .maskAlternate, .maskShift, .maskCommand, .maskSecondaryFn, .maskAlphaShift])
    }

    // MARK: Parts

    final class Tap: KeyWatch {
        private(set) var isRunning = false
        private unowned let owner: FakeKeyboard
        private let onChange: @MainActor (CGEventFlags?) -> Void

        init(_ owner: FakeKeyboard, _ onChange: @escaping @MainActor (CGEventFlags?) -> Void) { (self.owner, self.onChange) = (owner, onChange) }

        func start() -> Bool {
            if !isRunning, owner.isListeningAllowed { isRunning = true; owner.tapsStarted += 1 }
            return isRunning
        }

        func stop() { isRunning = false }
        func report(_ flags: CGEventFlags?) { if isRunning { onChange(flags) } }
    }

    final class Key: KeyRegistration {
        private unowned let owner: FakeKeyboard
        private let onChange: @MainActor (Bool) -> Void
        private var isGivenBack = false

        init(_ owner: FakeKeyboard, _ onChange: @escaping @MainActor (Bool) -> Void) { (self.owner, self.onChange) = (owner, onChange) }

        func giveBack() {
            if !isGivenBack { owner.givenBack += 1 }
            isGivenBack = true
        }

        /// Also after it was given back: an event may still be on its way.
        func report(_ isDown: Bool) { onChange(isDown) }
    }
}

extension CGEventFlags {
    static let control = ModifierKey.control.flags(on: .left)
    static let option = ModifierKey.option.flags(on: .left)
    static let rightOption = ModifierKey.option.flags(on: .right)
    static let shift = ModifierKey.shift.flags(on: .left)
    static let command = ModifierKey.command.flags(on: .left)
    static let fn = ModifierKey.function.flags(on: .left)
}

extension TalkShortcut {
    static func made(_ flags: CGEventFlags, _ key: OrdinaryKey? = nil) -> TalkShortcut {
        // Only for keys that pass the rules, so a test that gets this wrong stops here.
        try! checked(HeldKeys(flags: flags, key: key), takenByMac: []).get()
    }

    static let f5 = made([], OrdinaryKey(code: 96, typed: ""))
    static let fnF5 = made(.fn, OrdinaryKey(code: 96, typed: ""))
    static let rightCommand = made(ModifierKey.command.flags(on: .right))
    static let commandShift = made([.command, .shift])
    static let controlSpace = made(.control, OrdinaryKey(code: 49, typed: " "))
    static let controlOptionSpace = made([.control, .option], OrdinaryKey(code: 49, typed: " "))
}
