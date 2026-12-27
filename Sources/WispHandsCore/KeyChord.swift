// The key names, codes and other spellings come from Freefall's Keys.swift, and what is never sent from its Executor.swift (MIT, see
// THIRD_PARTY.md).
import CoreGraphics

/// A key with the modifiers held down with it, such as cmd+s.
public struct KeyChord: Hashable, Sendable {
    public let key: ChordKey
    public let modifiers: KeyModifiers

    public init(_ key: ChordKey, _ modifiers: KeyModifiers = []) {
        self.key = key
        self.modifiers = modifiers
    }

    /// Reads "cmd+shift+s", "return" or "cmd++", in any case. Nil for an unknown key, and for modifiers alone.
    public init?(parsing text: String) {
        let name = text.lowercased()
        let isPlusKey = name == "+" || name.hasSuffix("++")
        let rest = isPlusKey ? name.dropLast() : name[...]
        let parts = rest.split(separator: "+", omittingEmptySubsequences: false)
        guard let last = parts.last,
              let key = isPlusKey ? .character("+") : ChordKey(name: String(last)) else { return nil }
        let modifiers = parts.dropLast().map { KeyModifiers(name: String($0)) }
        guard !modifiers.contains(nil) else { return nil }
        self.init(key, KeyModifiers(modifiers.compactMap { $0 }))
    }

    /// Whether it is never sent, whatever is in front. The first ones lock the Mac, log out or open Force Quit, and Freefall saw a Mac lock
    /// although the keys went to one app only. The others open Spotlight, change apps or take a picture of the screen, so no app gets them.
    public var isForMacOSOnly: Bool { Self.forMacOSOnly.contains(KeyChord(key, modifiers.subtracting(.fn))) }

    private static let forMacOSOnly = Set([
        KeyChord(.character("q"), [.control, .command]), KeyChord(.character("q"), [.command, .shift]),
        KeyChord(.character("q"), [.command, .option, .shift]), KeyChord(.named(.escape), [.command, .option]),
        KeyChord(.named(.escape), [.command, .option, .shift]), KeyChord(.named(.space), .command), KeyChord(.named(.tab), .command),
        KeyChord(.named(.tab), [.command, .shift]),
    ] + "345".flatMap { [KeyChord(.character($0), [.command, .shift]), KeyChord(.character($0), [.command, .shift, .control])] })
}

public enum ChordKey: Hashable, Sendable {
    case named(NamedKey)
    /// What the key types without modifiers. Which key that is depends on the keyboard layout.
    case character(Character)

    /// Expects lowercase.
    init?(name: String) {
        if let key = NamedKey(rawValue: name) ?? NamedKey.otherNames[name] {
            self = .named(key)
        } else if let character = Self.spelledOut[name] ?? (name.count == 1 ? name.first : nil),
                  !character.isWhitespace, character.unicodeScalars.allSatisfy({ $0.properties.generalCategory != .control }) {
            self = .character(character)
        } else {
            return nil
        }
    }

    private static let spelledOut: [String: Character] = [
        "plus": "+", "minus": "-", "equal": "=", "equals": "=", "comma": ",", "period": ".", "slash": "/",
        "backslash": "\\", "semicolon": ";", "quote": "'", "backtick": "`", "grave": "`",
    ]
}

/// The modifier keys, with the bits `CGEventFlags` uses for them.
public struct KeyModifiers: OptionSet, Hashable, Sendable {
    public let rawValue: UInt64

    public init(rawValue: UInt64) {
        self.rawValue = rawValue
    }

    public static let shift = KeyModifiers(rawValue: CGEventFlags.maskShift.rawValue)
    public static let control = KeyModifiers(rawValue: CGEventFlags.maskControl.rawValue)
    public static let option = KeyModifiers(rawValue: CGEventFlags.maskAlternate.rawValue)
    public static let command = KeyModifiers(rawValue: CGEventFlags.maskCommand.rawValue)
    public static let fn = KeyModifiers(rawValue: CGEventFlags.maskSecondaryFn.rawValue)

    public var eventFlags: CGEventFlags { CGEventFlags(rawValue: rawValue) }

    /// Expects lowercase.
    init?(name: String) {
        switch name {
        case "cmd", "command", "super", "meta", "win", "⌘": self = .command
        case "shift", "⇧": self = .shift
        case "option", "opt", "alt", "⌥": self = .option
        case "control", "ctrl", "ctl", "⌃": self = .control
        case "fn": self = .fn
        default: return nil
        }
    }
}

/// Keys that have a name and the same code in every keyboard layout. Raw values are the names in "@do key" lines.
public enum NamedKey: String, CaseIterable, Sendable {
    case enter = "return"
    case tab, space, delete, escape, home, end, left, right, down, up
    case forwardDelete = "forwarddelete", pageUp = "pageup", pageDown = "pagedown"
    case f1, f2, f3, f4, f5, f6, f7, f8, f9, f10, f11, f12

    static let otherNames: [String: NamedKey] = [
        "enter": .enter, "ret": .enter, "↩": .enter, "esc": .escape, "spacebar": .space,
        "backspace": .delete, "bksp": .delete, "del": .forwardDelete, "forward_delete": .forwardDelete,
        "page_up": .pageUp, "pgup": .pageUp, "page_down": .pageDown, "pgdn": .pageDown,
        "arrowleft": .left, "arrowright": .right, "arrowup": .up, "arrowdown": .down,
    ]

    /// The virtual key code.
    public var code: UInt16 {
        switch self {
        case .enter: return 36
        case .tab: return 48
        case .space: return 49
        case .delete: return 51
        case .escape: return 53
        case .home: return 115
        case .pageUp: return 116
        case .forwardDelete: return 117
        case .end: return 119
        case .pageDown: return 121
        case .left: return 123
        case .right: return 124
        case .down: return 125
        case .up: return 126
        case .f1: return 122
        case .f2: return 120
        case .f3: return 99
        case .f4: return 118
        case .f5: return 96
        case .f6: return 97
        case .f7: return 98
        case .f8: return 100
        case .f9: return 101
        case .f10: return 109
        case .f11: return 103
        case .f12: return 111
        }
    }
}
