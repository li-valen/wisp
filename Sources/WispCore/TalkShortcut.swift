import CoreGraphics

/// The keys to hold while talking. It can only be made from keys that pass the rules, also when it is loaded.
///
/// There are three kinds: two to four modifiers on either side of the keyboard, one modifier that is seldom used, or an
/// ordinary key, which macOS then hands to Wisp and to no other app.
public struct TalkShortcut: Equatable, Sendable {
    /// In the order they are named in.
    public let modifiers: [ModifierKey]
    public let key: OrdinaryKey?

    /// Wisp's own choice until the user makes one.
    public static let standard = TalkShortcut(modifiers: [.control, .option], key: nil)
    public static let rightOption = TalkShortcut(modifiers: [.option], key: nil)
    public static let globe = TalkShortcut(modifiers: [.function], key: nil)
    /// What the panel offers without pressing anything.
    public static let ready = [standard, rightOption, globe]

    private init(modifiers: [ModifierKey], key: OrdinaryKey?) {
        self.modifiers = modifiers
        self.key = key
    }

    /// One modifier by itself. That is always the right one of the two, because the left ones are used all the time.
    public var isLone: Bool { key == nil && modifiers.count == 1 }
    /// Every VoiceOver command starts with these two.
    public var clashesWithVoiceOver: Bool { modifiers.contains(.control) && modifiers.contains(.option) }
    /// The modifiers without their sides.
    public var flags: CGEventFlags { modifiers.reduce([]) { $0.union($1.flag) } }
    /// What to register with macOS, for an ordinary key.
    public var stroke: KeyStroke? { key.map { KeyStroke(code: $0.code, modifiers: Set(modifiers)) } }

    // MARK: Names

    public var caps: [KeyCap] {
        guard isLone, let only = modifiers.first else { return HeldKeys.caps(of: modifiers, key) }
        return HeldKeys(flags: only.flags(on: .right), key: nil).caps
    }

    /// For the middle of a sentence: "Control and Option", "Right Option", "F5".
    public var name: String { Self.name(of: caps) }

    static func name(of caps: [KeyCap]) -> String {
        let names = caps.map(\.text)
        guard let last = names.last, names.count > 1 else { return names.first ?? "" }
        return names.dropLast().joined(separator: ", ") + " and " + last
    }

    // MARK: Rules

    /// - Parameter takenByMac: The keys that macOS uses itself on this Mac.
    public static func checked(_ held: HeldKeys, takenByMac: Set<KeyStroke>) -> Result<TalkShortcut, ShortcutRefusal> {
        let modifiers = held.modifiers
        if held.key == nil, modifiers.count == 1, let only = modifiers.first, only != .function, only != .shift,
           !only.isAlone(on: .right, in: held.flags) { return .failure(.leftAlone(only)) }
        let shortcut = TalkShortcut(modifiers: modifiers, key: held.key)
        let refusal = shortcut.key.map { shortcut.refusal(of: $0, takenByMac) } ?? shortcut.refusalOfModifiers
        return refusal.map { .failure($0) } ?? .success(shortcut)
    }

    private static let most = 4

    private var refusalOfModifiers: ShortcutRefusal? {
        if modifiers == [.shift] { return .shiftAlone }
        return modifiers.count > Self.most ? .tooMany : nil
    }

    private func refusal(of key: OrdinaryKey, _ takenByMac: Set<KeyStroke>) -> ShortcutRefusal? {
        if modifiers.contains(.function) { return .fnWithKey }
        if modifiers.isEmpty, !key.isFunctionKey { return key.isBasic ? .basic(key.name) : .typing(key.name) }
        if modifiers == [.shift], !key.isFunctionKey { return .capitals(name) }
        if stroke.map({ takenByMac.union(Self.alwaysTaken).contains($0) }) ?? false { return .usedByMac(name) }
        return modifiers == [.command] && Self.usedByApps.contains(key.name) ? .usedByApps(name) : nil
    }

    /// Switching apps and forcing one to quit, which macOS does not have on its list.
    private static let alwaysTaken: Set = [
        KeyStroke(code: 48, modifiers: [.command]), KeyStroke(code: 48, modifiers: [.shift, .command]),
        KeyStroke(code: 53, modifiers: [.option, .command]),
    ]
    /// With Command: what nearly every app has in its menus, such as Copy and Save.
    private static let usedByApps: Set = ["A", "C", "F", "H", "M", "N", "O", "P", "Q", "S", "T", "V", "W", "X", "Z", ","]
}

// MARK: - Saving

extension TalkShortcut: Codable {
    private enum CodingKeys: CodingKey { case modifiers, key }

    /// Goes through the same rules as a new choice, so that settings that were changed from outside cannot give Wisp the
    /// letter E.
    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        let modifiers = try values.decode([ModifierKey].self, forKey: .modifiers)
        let key = try values.decodeIfPresent(OrdinaryKey.self, forKey: .key)
        let flags = modifiers.reduce(CGEventFlags()) { $0.union($1.flags(on: .right)) }
        let isRepeated = Set(modifiers).count != modifiers.count
        guard !isRepeated, !(modifiers.isEmpty && key == nil) else {
            throw DecodingError.dataCorruptedError(forKey: .modifiers, in: values, debugDescription: "not a shortcut")
        }
        self = try Self.checked(HeldKeys(flags: flags, key: key), takenByMac: []).get()
    }

    public func encode(to encoder: Encoder) throws {
        var values = encoder.container(keyedBy: CodingKeys.self)
        try values.encode(modifiers, forKey: .modifiers)
        try values.encodeIfPresent(key, forKey: .key)
    }
}

// MARK: - Refusals

/// Why some keys cannot be the shortcut.
public enum ShortcutRefusal: Error, Equatable, Sendable {
    case leftAlone(ModifierKey)
    case shiftAlone, tooMany, capsLock, fnWithKey
    case typing(String), basic(String), capitals(String)
    case usedByMac(String), usedByApps(String)
    /// macOS turned the key down when Wisp asked for it.
    case notGiven(String)

    /// One line for the panel. The longest names may need a second one.
    public var reason: String {
        switch self {
        case .leftAlone(let key): return "Left \(key.name) is too busy. Try the right one."
        case .shiftAlone: return "Shift is for typing. Add another key."
        case .tooMany: return "That is too many. Four keys are the most."
        case .capsLock: return "Caps Lock cannot be held. Try another key."
        case .fnWithKey: return "Leave out Fn. macOS does not pass it on."
        case .typing(let name): return "\(name) is for typing. Add Option or Command."
        case .basic(let name): return "\(name) is needed by itself. Add another key."
        case .capitals(let name): return "\(name) is for typing. Add Command."
        case .usedByMac(let name): return "macOS uses \(name) itself."
        case .usedByApps(let name): return "Apps need \(name). Try other keys."
        case .notGiven(let name): return "macOS did not hand over \(name)."
        }
    }
}
