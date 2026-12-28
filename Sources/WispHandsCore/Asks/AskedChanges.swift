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

    /// - Parameter thing: What the step is about: the commands, or the name of the switch.
    func includes(_ change: MacChange, for thing: String) -> Bool {
        if isTheirOwnDoing { return true }
        let now = AskedWords(words), question = last.map { AskedWords($0.user) }, answer = last.map { AskedWords($0.assistant) }
        guard !now.forbids(change, thing) else { return false }
        if now.orders(change, thing, after: [question, answer].compactMap { $0 }) { return true }
        let offer = answer?.offer, isYes = AskedWords.isYes(words)
        if isYes, question?.orders(change, thing) == true || answer?.offers(change, thing, about: question) == true { return true }
        // "Do it for me" is about all that was shown, unless Claude has asked something: then it is about that.
        let isHandingOver = HandoverWords.scope(of: words, after: .howTo) != nil
        return isHandingOver && offer == nil && answer?.speaks(of: change, thing) == true
    }
}
