import WispCore

/// What the person's own words asked for, of the things that change the Mac itself. Only looked at when such a step comes up. Never logged.
public struct AskedChanges: Equatable, Sendable {
    private let words: String
    private let last: Exchange?
    /// The commands on the boards that are open. They were shown and never spoken, so `last` has nothing of them.
    private let shown: [String]
    private let isTheirOwnDoing: Bool
    /// What they had asked for before, in the same task.
    private var before: [AskedChanges] = []

    /// They do it themselves, as with "click" while they point at the button.
    public static let everything = AskedChanges(words: "", last: nil, shown: [], isTheirOwnDoing: true)
    public static let nothing = AskedChanges(in: "")

    private init(words: String, last: Exchange?, shown: [String], isTheirOwnDoing: Bool) {
        (self.words, self.last, self.shown, self.isTheirOwnDoing) = (words, last, shown, isTheirOwnDoing)
    }

    /// - Parameters:
    ///   - last: What was said before. "Yes" and "go on" are about that: Claude may have asked whether it shall restart the Mac.
    ///   - shown: The commands that stand on a board while they say it.
    public init(in words: String, after last: Exchange? = nil, onBoards shown: [String] = []) {
        self.init(words: words, last: last, shown: shown, isTheirOwnDoing: false)
    }

    /// They have said this in the middle of a task.
    func following(_ earlier: AskedChanges) -> AskedChanges {
        var next = self
        next.before = [earlier]
        return next
    }

    /// - Parameter thing: What the step is about: the commands, or the name of the switch.
    func includes(_ change: MacChange, for thing: String) -> Bool {
        if isTheirOwnDoing { return true }
        guard !AskedWords(words).forbids(change, thing) else { return false }
        // "No, don't restart it" says nothing of the Mac. Whatever they take back there, they are asked then.
        return asks(change, for: thing) || !AskedWords.takesBack(words) && before.contains { $0.includes(change, for: thing) }
    }

    private func asks(_ change: MacChange, for thing: String) -> Bool {
        let now = AskedWords(words), question = last.map { AskedWords($0.user) }, answer = last.map { AskedWords($0.assistant) }
        if now.orders(change, thing, after: [question, answer].compactMap { $0 }) { return true }
        let offer = answer?.offer, isYes = AskedWords.isYes(words), offersIt = answer?.offers(change, thing, about: question) == true
        if isYes, offersIt { return true }
        // "Restart my Mac." "Pages has a new text in it. Save it first?" "No." Whatever they answer, that wish stands.
        if question?.orders(change, thing) == true, isYes || offer != nil && !offersIt && !AskedWords.callsOff.matches(AskedWords.plain(words)) { return true }
        // "Do it for me" is about all that was shown, unless Claude has asked something: then it is about that.
        let isHandingOver = HandoverWords.scope(of: words, after: .howTo) != nil
        if isHandingOver, offer == nil, answer?.speaks(of: change, thing) == true { return true }
        let isAboutTheBoard = isHandingOver || now.runsWhatIsThere || isYes && offer?.isOnlyGoingAhead == true
        return isAboutTheBoard && shown.contains { Self.does(change, $0, like: thing) }
    }

    /// Whether the command does the same. A script has to come from the same place.
    private static func does(_ change: MacChange, _ command: String, like thing: String) -> Bool {
        guard ShellCommands.changes(of: command).contains(change) else { return false }
        return change != .script || !WebHosts.addresses(in: command).isDisjoint(with: WebHosts.addresses(in: thing))
    }
}
