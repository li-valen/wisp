import CoreGraphics

/// What an item of the menu bar says about itself. Its shortcut stands there as the app has set it, whichever keyboard is in use.
public struct MenuItemFacts: Equatable, Sendable {
    public let title: String
    /// Apps look at that once they are asked. One that is not active dims whatever is meant for its window, although nothing is wrong with it.
    public let isEnabled: Bool
    /// Such as "S", or a sign without a letter for a key that has a name.
    public let letter: String?
    /// Of a key that has the same code in every keyboard layout, such as F5.
    public let code: Int?
    public let modifiers: KeyModifiers
    /// Such as "✓".
    public let mark: String?

    public init(title: String, isEnabled: Bool = true, letter: String? = nil, code: Int? = nil, modifiers: KeyModifiers = [], mark: String? = nil) {
        (self.title, self.isEnabled, self.letter, self.code, self.modifiers, self.mark) = (title, isEnabled, letter, code, modifiers, mark)
    }

    /// From the bits of `AXMenuItemCmdModifiers`. Command counts unless one of them says no.
    public static func modifiers(_ bits: Int) -> KeyModifiers {
        let others: [(Int, KeyModifiers)] = [(1, .shift), (2, .option), (4, .control), (16, .fn)]
        return others.reduce(bits & 8 == 0 ? .command : []) { bits & $1.0 == 0 ? $0 : $0.union($1.1) }
    }

    public func has(_ chord: KeyChord) -> Bool {
        switch chord.key {
        case let .named(key):
            // Whether F5 needs the Fn key depends on the keyboard.
            guard modifiers.subtracting(.fn) == chord.modifiers.subtracting(.fn) else { return false }
            return code == Int(key.code) || Self.signs[key].map { letter == $0 } ?? false
        case let .character(character): return modifiers == chord.modifiers && letter?.lowercased() == String(character)
        }
    }

    /// Some items only have these.
    private static let signs: [NamedKey: String] = [.enter: "\r", .tab: "\t", .space: " ", .delete: "\u{8}", .escape: "\u{1B}"]
}

extension KeyChord {
    /// Whether an app may have it as an item of its menus. Without Command and Control only F5 and the like are.
    var mayBeInMenu: Bool {
        if !modifiers.isDisjoint(with: [.command, .control]) { return !isForMacOSOnly }
        guard case let .named(key) = key else { return false }
        return Self.functionKeys.contains(key)
    }

    private static let functionKeys: Set<NamedKey> = [.f1, .f2, .f3, .f4, .f5, .f6, .f7, .f8, .f9, .f10, .f11, .f12]

    /// Whether a text does it by itself: it moves the cursor, deletes, or selects all.
    public var isDoneByText: Bool { movesInText || self == KeyChord(.character("a"), .command) }

    /// Moves the cursor in a text or deletes there. These are no items of a menu, so an app does them although it is not active.
    public var movesInText: Bool {
        guard modifiers.contains(.command), !modifiers.contains(.control), case let .named(key) = key else { return false }
        return [.left, .right, .up, .down, .delete].contains(key)
    }
}

/// The item of a menu that a shortcut stands for. It is judged by its name, as if somebody had chosen it, and it is what gets pressed.
struct ShortcutItem: Equatable, Sendable {
    let name: String
    let item: FocusMark
}

extension ActionContext {
    /// The item that the shortcut of the step stands for, and its full title.
    public func shortcutItem<Node: AccessNode>(as kind: Node.Type) -> (node: Node, name: String)? {
        extras.shortcut.flatMap { shortcut in shortcut.item.element(as: kind).map { ($0, shortcut.name) } }
    }
}
