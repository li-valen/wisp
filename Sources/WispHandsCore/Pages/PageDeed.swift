import Foundation

/// One thing that Wisp does in a page itself, by asking the browser and not with the mouse: for a window or tab that is not in front. The script is a constant of
/// the app (`PageMoves` in WispHands), and this is all that goes into it. Whatever Claude or a page has written goes in as data and can never become code.
public struct PageDeed: Equatable, Sendable {
    public enum Act: Equatable, Sendable {
        case press(twice: Bool)
        /// `replaces`: what stood there goes, as in a field of one line.
        case fill([Piece], replaces: Bool)
        case key(name: String, code: Int, withShift: Bool)
        case choose(String)
        case selectAll
        /// In CSS pixels.
        case scroll(right: Double, down: Double)
        /// Brings it into sight.
        case show
        /// Whether that text stands there by now.
        case holds(String)
        /// Changes nothing, and says how the page looks now.
        case look
        case focus
        case back, forward, reload
    }

    public enum Piece: Equatable, Sendable {
        case words(String)
        case enter
        /// A new line where Return would send: with Shift, or with Option.
        case line(withOption: Bool)
    }

    /// Where in the page.
    public enum Spot: Equatable, Sendable {
        /// Down from its root, as `TabSight` has it.
        case path(String)
        /// Parts of what can be seen of the page, from 0 to 1.
        case place(x: Double, y: Double)
        /// What has the focus there, or the page itself.
        case focus
    }

    /// What has to be there. If something else is, nothing happens.
    public enum Want: String, Sendable { case text, choice, check, any }

    public let act: Act
    public let want: Want
    /// What it is called. Empty if it says nothing about itself.
    public let name: String
    /// Whether a link that would open another tab or window comes into this one. No script can open one.
    public let staysHere: Bool

    public init(_ act: Act, on kind: ElementKind? = nil, called name: String = "", staysHere: Bool = false) {
        (self.act, self.name, self.staysHere) = (act, name, staysHere)
        switch kind {
        case .field, .search, .area, .combo, .password: want = .text
        case .popup: want = if case .choose = act { .choice } else { .any }
        case .checkbox, .switch, .radio: want = .check
        case .button, .link, .tab, .item, .slider, .stepper, .disclosure, .row, .cell, nil: want = .any
        }
    }

    /// The script followed by its one argument.
    /// - Parameter address: Of the page that is meant, whole. Another one does nothing and says so.
    public func call(_ script: String, at spot: Spot, in address: String) -> String {
        var fields = ["\"page\":\(PageQuestion.quoted(PageAddress.wholeMark(of: address)))", "\"want\":\"\(want.rawValue)\"", "\"name\":\(PageQuestion.quoted(Self.folded(name)))", "\"here\":\(staysHere)"]
        switch spot {
        case let .path(path): fields += ["\"path\":\(PageQuestion.quoted(path))", "\"x\":null", "\"y\":null"]
        case let .place(x, y): fields += ["\"path\":null", "\"x\":\(PageQuestion.number(x))", "\"y\":\(PageQuestion.number(y))"]
        case .focus: fields += ["\"path\":null", "\"x\":null", "\"y\":null"]
        }
        return script + "({\((fields + act.fields).joined(separator: ","))})"
    }

    /// Only its letters and digits, small and not all of a long one: a page and accessibility write the rest in different ways. `PageMoves` does the same.
    static func folded(_ name: String) -> String {
        let signs = name.unicodeScalars.lazy.filter { sign in
            sign.value < 0x80 ? sign.properties.isAlphabetic || ("0"..."9").contains(sign) : !showsNothing(sign.value)
        }
        // As JavaScript counts letters.
        var out = ""
        for sign in signs {
            out += sign.properties.lowercaseMapping
            if out.utf16.count >= 60 { break }
        }
        return out
    }

    private static func showsNothing(_ value: UInt32) -> Bool {
        (0x7F...0xA0).contains(value) || value == 0xAD || (0x200B...0x200F).contains(value) || (0x2028...0x202E).contains(value) || value == 0xFEFF
    }
}

extension PageDeed.Act {
    /// Whether text or a key goes in.
    public var writes: Bool {
        switch self {
        case .fill, .key, .selectAll: return true
        case .press, .choose, .scroll, .show, .holds, .look, .focus, .back, .forward, .reload: return false
        }
    }

    fileprivate var fields: [String] {
        switch self {
        case let .press(twice): return ["\"act\":\"press\"", "\"twice\":\(twice)"]
        case let .fill(pieces, replaces): return ["\"act\":\"fill\"", "\"replaces\":\(replaces)", "\"text\":[\(pieces.map(\.sign).map(PageQuestion.quoted).joined(separator: ","))]"]
        case let .key(name, code, withShift): return ["\"act\":\"key\"", "\"key\":\(PageQuestion.quoted(name))", "\"code\":\(code)", "\"shift\":\(withShift)"]
        case let .choose(title): return ["\"act\":\"choose\"", "\"title\":\(PageQuestion.quoted(title))"]
        case .selectAll: return ["\"act\":\"all\""]
        case let .scroll(right, down): return ["\"act\":\"scroll\"", "\"right\":\(Self.whole(right))", "\"down\":\(Self.whole(down))"]
        case .show: return ["\"act\":\"show\""]
        case let .holds(text): return ["\"act\":\"holds\"", "\"text\":[\(PageQuestion.quoted("t" + text))]"]
        case .look: return ["\"act\":\"look\""]
        case .focus: return ["\"act\":\"focus\""]
        case .back: return ["\"act\":\"back\""]
        case .forward: return ["\"act\":\"forward\""]
        case .reload: return ["\"act\":\"reload\""]
        }
    }

    private static func whole(_ value: Double) -> Int { value.isFinite ? Int(min(max(value, -1_000_000), 1_000_000)) : 0 }
}

extension PageDeed.Piece {
    fileprivate var sign: String {
        switch self {
        case let .words(words): return "t" + words
        case .enter: return "e"
        case let .line(withOption): return withOption ? "o" : "s"
        }
    }

    /// The pieces of a text, as they would be typed. Nil if a Tab is in it: only the browser knows where that leads.
    public static func pieces(of text: String) -> [PageDeed.Piece]? {
        var pieces: [PageDeed.Piece] = [], words = ""
        func flush() {
            if !words.isEmpty { pieces.append(.words(words)) }
            words = ""
        }
        for letter in text {
            if letter == "\t" { return nil }
            if letter.isNewline {
                flush()
                pieces.append(.enter)
            } else if let key = ChatLines.key(for: letter) {
                flush()
                pieces.append(.line(withOption: key.modifiers.contains(.option)))
            } else if letter.unicodeScalars.first?.properties.generalCategory != .control { words.append(letter) }
        }
        flush()
        return pieces
    }
}

/// What the page says about a deed. The page may have forged it, so whatever does not fit makes all of it void. The worst that a forged one does is that Wisp takes
/// something for done that is not, as a page can always pretend.
public struct PageAnswer: Equatable, Sendable {
    public enum State: String, Sendable {
        case done
        /// The page does it itself, and maybe only in a moment.
        case later
        /// Something else is there, or nothing.
        case missing
        /// It is there, but something lies over it.
        case covered
        /// It lies in a frame of another site.
        case foreign
        case dimmed, password
        /// A riddle that only a human may solve is open.
        case human
        /// It would ask for a file, open its menu, or lead to another app or tab.
        case file, menu, outside, newTab
        /// The text is no date, time or number as the field wants it.
        case format
        /// The field has taken nothing of the text.
        case notTaken
        case noField, noFocus, noOption, noKey
        case trouble
    }

    public let state: State
    /// How the page looked before and right after. Empty where nobody has looked.
    public let before: String, after: String
    /// Of a scroll: how far, in CSS pixels, or "page" if the page has taken it itself.
    public let more: String

    public init(_ state: State, before: String = "", after: String = "", more: String = "") { (self.state, self.before, self.after, self.more) = (state, before, after, more) }

    public init?(_ text: String) {
        let parts = text.split(separator: "\t", omittingEmptySubsequences: false).map(String.init)
        guard parts.count == 5, parts[0] == "deed1", let state = State(rawValue: parts[1]), parts[2...].allSatisfy({ $0.utf8.count <= 16 }) else { return nil }
        self.init(state, before: parts[2], after: parts[3], more: parts[4])
    }
}
