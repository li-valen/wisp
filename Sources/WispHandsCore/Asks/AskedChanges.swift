import WispCore

/// What the person's own words asked for, of the things that change the Mac itself. Only looked at when such a step comes up. Never logged.
public struct AskedChanges: Equatable, Sendable {
    private let words: String
    private let last: Exchange?
    private let isTheirOwnDoing: Bool

    /// They do it themselves, as with "click" while they point at the button.
    public static let everything = AskedChanges(words: "", last: nil, isTheirOwnDoing: true)
    public static let nothing = AskedChanges(in: "")

    private init(words: String, last: Exchange?, isTheirOwnDoing: Bool) { (self.words, self.last, self.isTheirOwnDoing) = (words, last, isTheirOwnDoing) }

    /// - Parameter last: What was said before. "Yes" and "go on" are about that: Claude may have asked whether it shall restart the Mac.
    public init(in words: String, after last: Exchange? = nil) { self.init(words: words, last: last, isTheirOwnDoing: false) }

    /// - Parameter thing: What the step is about: the command, or the name of the switch.
    func includes(_ change: MacChange, for thing: String) -> Bool {
        if isTheirOwnDoing { return true }
        let earlier = last.map { [AskedWords($0.user), AskedWords(offer: $0.assistant)] } ?? []
        if AskedWords(words).ask(for: change, about: thing, after: earlier) { return true }
        // "Do it for me" is about all that was shown, unless Claude has asked something: then it is about that.
        if let shown = last?.assistant, !shown.contains("?"), HandoverWords.scope(of: words, after: .howTo) != nil, AskedWords(shown: shown).ask(for: change, about: thing) {
            return true
        }
        return AskedWords.isOnlyYes(words) && earlier.contains { $0.ask(for: change, about: thing) }
    }
}
