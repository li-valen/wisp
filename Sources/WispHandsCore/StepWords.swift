// What the loop has to know about a command: where it acts, what it types, and what to call it in a question.
import CoreGraphics
import Foundation

extension HandCommand {
    /// Whether it acts on something that can move away or change before the step runs.
    var hasTarget: Bool {
        switch self {
        case .click, .drag: return true
        case let .type(_, target): return target != nil
        // Scrolling does the same a little further on, and the others have no place.
        case .scroll, .key, .open, .wait, .menu, .focus, .done: return false
        }
    }

    /// Whether it goes to whatever is in front, so that this has to be what Claude saw.
    var needsWhatClaudeSaw: Bool {
        switch self {
        case .key, .menu, .type(_, nil), .scroll(_, _, nil): return true
        default: return hasPixel
        }
    }

    /// A pixel is only right as long as the window is where it was in the picture.
    var hasPixel: Bool {
        targets.contains { if case .pixel = $0 { return true } else { return false } }
    }

    /// The screens that its pixels are on.
    var pixelScreens: [Int] {
        targets.compactMap { if case let .pixel(pixel) = $0 { return pixel.screen } else { return nil } }
    }

    private var targets: [HandTarget] {
        switch self {
        case let .click(target, _): return [target]
        case let .type(_, target), let .scroll(_, _, target): return [target].compactMap { $0 }
        case let .drag(from, to): return [from, to]
        case .key, .open, .wait, .menu, .focus, .done: return []
        }
    }

    /// Whether it can bring another app or window to the front.
    public var mayBringSomethingUp: Bool {
        switch self {
        case .click, .key, .open, .drag, .menu, .focus: return true
        case .type: return pressesReturn
        case .scroll, .wait, .done: return false
        }
    }

    /// Whether it makes no difference to the step what is on the screen.
    var standsAlone: Bool {
        switch self {
        case .open, .focus, .done: return true
        case .click, .type, .key, .scroll, .drag, .wait, .menu: return false
        }
    }

    var isTyping: Bool {
        if case .type = self { return true }
        return false
    }

    /// What it comes to there. On a pop-up button a text is none, but the item to choose. Then the step does what an item of a menu does, and that is
    /// what it is asked about, waited for and remembered as.
    func meaning(in context: ActionContext) -> HandCommand {
        if case let .type(title, _?) = self, context.kind == .popup { return .menu([title]) }
        return self
    }

    /// The first of the things it acts on that is from the list.
    var element: ElementID? {
        for case let .element(id) in targets { return id }
        return nil
    }

    /// What it acts on, if Claude has only named it.
    var nameOfTarget: String? {
        for case let .named(name) in targets { return name }
        return nil
    }

    /// The same step, now that it is known which element that is.
    func aimed(at element: ElementID) -> HandCommand {
        switch self {
        case let .click(_, kind): return .click(.element(element), kind)
        case let .type(text, _?): return .type(text: text, into: .element(element))
        case let .scroll(direction, steps, _?): return .scroll(direction, steps: steps, at: .element(element))
        case .type, .scroll, .drag, .key, .open, .wait, .menu, .focus, .done: return self
        }
    }

    /// Never logged.
    var typedText: String {
        if case let .type(text, _) = self { return text }
        return ""
    }

    var pressesReturn: Bool {
        switch self {
        case let .type(text, _): return text.contains(where: \.isNewline)
        case let .key(chord, _): return chord == KeyChord(.named(.enter))
        default: return false
        }
    }

    /// Whether a Return or Space in it presses whatever has the focus then. That is what it is judged by.
    public var pressesFocus: Bool { pressesReturn || beginsWithPress }

    /// Whether it types more than Return and Tab.
    var typesWords: Bool { typedText.contains { !$0.isNewline && $0 != "\t" } }

    /// Whether Return or Space is the first thing it does, which presses a button that has the focus.
    var beginsWithPress: Bool {
        switch self {
        case let .key(chord, _): return chord.mayPress
        case let .type(text, _): return text.first?.isNewline == true
        default: return false
        }
    }

    /// Whether it can put something on the line of a terminal that Wisp does not know: an earlier command, a paste, or what Tab adds.
    func fillsInUnknown(on context: ActionContext) -> Bool {
        switch self {
        case let .type(text, _): return text.contains("\t")
        case let .menu(titles): return PasteItem.isPaste(title: titles.last ?? "", letter: context.letter)
        case let .key(chord, _):
            switch chord.key {
            case .named(.up), .named(.down), .named(.tab): return true
            // Control+C and Control+U leave nothing there.
            case let .character(letter):
                return chord.modifiers == .command && letter == "v" || chord.modifiers == .control && !"cu".contains(letter)
            default: return false
            }
        default: return false
        }
    }

    /// What is left standing behind the last Return of this step.
    var typedAfterReturn: String {
        typedText.lastIndex(where: \.isNewline).map { String(typedText[typedText.index(after: $0)...]) } ?? ""
    }
}

extension RiskQuestion {
    init(risk: Risk?, command: HandCommand, aim: Aim) {
        let app = aim.context.app
        // Without a risk it is about who wants it, and then an address says the most.
        let address = risk == nil ? command.address.map(Self.shortAddress) : nil
        self.init(
            risk: risk, app: Self.short(app?.name ?? ""), name: address ?? Self.name(of: command, aim: aim),
            window: risk == .send ? Self.short(app?.window ?? "") : "",
            place: aim.point ?? app?.frame.map { CGPoint(x: $0.midX, y: $0.midY) }, isCovered: (app?.sight ?? .inFront) != .inFront
        )
    }

    /// The button or key that does it. Typed text is not shown.
    private static func name(of command: HandCommand, aim: Aim) -> String {
        switch command.meaning(in: aim.context) {
        case let .key(chord, _): return aim.context.extras.shortcut.map { short($0.name) } ?? chord.spelledOut
        case let .type(text, _) where text.contains(where: \.isNewline): return KeyChord(.named(.enter)).spelledOut
        case .type: return "Typing"
        // Claude may have shortened the title.
        case .menu where aim.context.kind == .item && !aim.context.name.isEmpty: return short(aim.context.name)
        case let .menu(titles): return short(titles.last ?? "This menu item")
        case let .open(name), let .focus(app: name): return short(name)
        case .click: return short([aim.context.name, aim.label].first { !$0.isEmpty } ?? "This click")
        case .drag: return "This drag"
        case .scroll, .wait, .done: return "This step"
        }
    }

    /// The name often comes from the page. Without marks that end the quote or turn the direction of the text, it cannot
    /// change what the question says.
    static func short(_ name: String) -> String {
        let line = ElementListText.oneLine(name, limit: ListLimits.nameCharacters)
        return String(String.UnicodeScalarView(line.unicodeScalars.map { quotes.contains($0) ? "'" : $0 }))
    }

    /// The end of a long host says whose it is: "www.paypal.com.evil.example" is not PayPal's.
    private static func shortAddress(_ address: String) -> String {
        let room = ListLimits.nameCharacters, start = "https://".count
        guard let host = URL(string: address)?.host(), host.count > room - start - 1 else { return short(address) }
        return "…" + short(String(host.suffix(room - 1)))
    }

    private static let quotes = Set("\"“”„‟«»＂〝〞".unicodeScalars)
}

extension KeyChord {
    /// Return and Space press the button that has the focus.
    var mayPress: Bool { [.named(.enter), .named(.space)].contains(key) }

    /// Such as "Command+Return".
    var spelledOut: String {
        let names: [(KeyModifiers, String)] = [
            (.control, "Control"), (.option, "Option"), (.shift, "Shift"), (.command, "Command"), (.fn, "Fn"),
        ]
        return (names.filter { modifiers.contains($0.0) }.map(\.1) + [key.spelledOut]).joined(separator: "+")
    }
}

private extension ChordKey {
    var spelledOut: String {
        switch self {
        case .named(.pageUp): return "Page Up"
        case .named(.pageDown): return "Page Down"
        case .named(.forwardDelete): return "Forward Delete"
        case let .named(key): return key.rawValue.capitalized
        case let .character(character): return character.uppercased()
        }
    }
}
