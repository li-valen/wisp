import CoreGraphics
import Foundation

/// The keys that are held together with others, in the order Wisp names them.
public enum ModifierKey: String, Codable, CaseIterable, Sendable {
    case function = "fn", control, option, shift, command

    public enum Side: Sendable { case left, right }

    public var name: String { self == .function ? "Fn" : rawValue.capitalized }
    /// The name of its sign in SF Symbols.
    public var symbol: String { self == .function ? "globe" : rawValue }

    public var flag: CGEventFlags {
        switch self {
        case .function: return .maskSecondaryFn
        case .control: return .maskControl
        case .option: return .maskAlternate
        case .shift: return .maskShift
        case .command: return .maskCommand
        }
    }

    /// Which of two equal keys is down, from the device bits of the flags. Fn exists only once.
    private func bit(on side: Side) -> CGEventFlags {
        let bits: (left: UInt64, right: UInt64)
        switch self {
        case .function: bits = (0, 0)
        case .control: bits = (0x1, 0x2000)
        case .option: bits = (0x20, 0x40)
        case .shift: bits = (0x2, 0x4)
        case .command: bits = (0x8, 0x10)
        }
        return CGEventFlags(rawValue: side == .left ? bits.left : bits.right)
    }

    /// The bits of both sides.
    var sides: CGEventFlags { bit(on: .left).union(bit(on: .right)) }

    /// What macOS reports while this key is down.
    public func flags(on side: Side) -> CGEventFlags { flag.union(bit(on: side)) }

    /// Whether only the key on that side is down.
    func isAlone(on side: Side, in flags: CGEventFlags) -> Bool {
        flags.contains(flag) && flags.intersection(sides) == bit(on: side)
    }

    static func held(in flags: CGEventFlags) -> [ModifierKey] { allCases.filter { flags.contains($0.flag) } }
}

/// A key that is not a modifier: its place on the keyboard, and what is written on it.
public struct OrdinaryKey: Codable, Equatable, Sendable {
    public let code: UInt16
    private let label: String

    private static let longestLabel = 3

    /// - Parameter typed: What the key types without any modifier, which depends on the keyboard layout.
    public init(code: UInt16, typed: String) {
        self.code = code
        label = typed.uppercased().trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Never a text that somebody else put into the settings: a label is as short as what a key types.
    public var name: String {
        if let name = Self.names[code] { return name }
        let isUsable = !label.isEmpty && label.count <= Self.longestLabel && label.unicodeScalars.allSatisfy(Self.isPrinted)
        return isUsable ? label : "Key \(code)"
    }

    /// F1 to F20, which type nothing.
    var isFunctionKey: Bool { Self.functionKeys.contains(code) }
    /// macOS marks these with Fn whether that key is down or not.
    var carriesFn: Bool { isFunctionKey || Self.movingKeys[code] != nil }
    var isEscape: Bool { code == 53 }
    /// Every app needs these keys as they are. They type no letter.
    var isBasic: Bool { Self.basicKeys[code] != nil || Self.movingKeys[code] != nil }
    /// Arrows, Return, Delete and the like. Together with Option or Command, they move and delete in every text field.
    var isForEditing: Bool { Self.editingKeys.contains(code) }

    private static func isPrinted(_ scalar: Unicode.Scalar) -> Bool {
        // The private area is where macOS puts keys without a letter.
        !CharacterSet.controlCharacters.contains(scalar) && scalar.properties.generalCategory != .privateUse
    }

    private static let functionKeys: [UInt16] = [
        122, 120, 99, 118, 96, 97, 98, 100, 101, 109, 103, 111, 105, 107, 113, 106, 64, 79, 80, 90,
    ]
    private static let basicKeys: [UInt16: String] = [36: "Return", 48: "Tab", 49: "Space", 53: "Esc", 51: "Delete", 76: "Enter"]
    private static let movingKeys: [UInt16: String] = [
        114: "Help", 115: "Home", 116: "Page Up", 117: "Forward Delete", 119: "End", 121: "Page Down",
        123: "Left Arrow", 124: "Right Arrow", 125: "Down Arrow", 126: "Up Arrow",
    ]
    private static let editingKeys = Set(movingKeys.keys).subtracting([114]).union([36, 51, 76])
    private static let names = basicKeys
        .merging(movingKeys) { $1 }
        .merging(functionKeys.enumerated().map { ($1, "F\($0 + 1)") }) { $1 }
}

/// A key together with its modifiers, as macOS registers it.
public struct KeyStroke: Hashable, Sendable {
    public let code: UInt16
    public let modifiers: Set<ModifierKey>

    public init(code: UInt16, modifiers: Set<ModifierKey>) {
        self.code = code
        self.modifiers = OrdinaryKey(code: code, typed: "").carriesFn ? modifiers.subtracting([.function]) : modifiers
    }
}

/// One key as it is drawn in the panel.
public struct KeyCap: Hashable, Sendable {
    public let symbol: String?
    public let text: String

    public init(symbol: String?, text: String) {
        self.symbol = symbol
        self.text = text
    }
}

/// Keys that are down at the same time.
public struct HeldKeys: Equatable, Sendable {
    public let flags: CGEventFlags
    public let key: OrdinaryKey?

    public init(flags: CGEventFlags, key: OrdinaryKey?) {
        self.flags = flags
        self.key = key
    }

    public static let none = HeldKeys(flags: [], key: nil)

    /// Fn counts here, also with F5: on most Mac keyboards that key only comes out while Fn is down. `ShortcutRecorder` takes
    /// it out of the flags where macOS only seems to report it.
    var modifiers: [ModifierKey] { ModifierKey.held(in: flags) }
    var isEmpty: Bool { modifiers.isEmpty && key == nil }

    /// A single key is shown with its side, because that decides whether it can be chosen.
    public var caps: [KeyCap] {
        guard key == nil, modifiers.count == 1, let only = modifiers.first, only != .function else {
            return Self.caps(of: modifiers, key)
        }
        let side = only.isAlone(on: .right, in: flags) ? "Right" : "Left"
        return [KeyCap(symbol: only.symbol, text: "\(side) \(only.name)")]
    }

    static func caps(of modifiers: [ModifierKey], _ key: OrdinaryKey?) -> [KeyCap] {
        modifiers.map { KeyCap(symbol: $0.symbol, text: $0.name) } + (key.map { [KeyCap(symbol: nil, text: $0.name)] } ?? [])
    }
}
