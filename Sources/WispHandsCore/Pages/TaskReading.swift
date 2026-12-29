import CoreGraphics

/// The pages that Claude reads for one answer.
@MainActor
final class TaskReading {
    /// So that an answer cannot go on reading for good.
    static let most = 6

    private let pages: any PageReading
    private let start: PageStart
    private var count = 0
    /// What Claude has read, and what may still be done.
    private lazy var rule = StepRule(start)
    /// The apps that Claude has seen in this answer, the newest first, each as it was seen last.
    private var seen: [PageOwner] = []
    private var hasSeen = false

    init(_ pages: any PageReading, _ start: PageStart) { (self.pages, self.start) = (pages, start) }

    /// Call it with each look that Claude gets.
    func saw(_ look: ScreenLook) {
        let owner = look.list.app.map(PageOwner.app)
        if !hasSeen { (hasSeen, rule.title) = (true, owner?.pageTitle ?? "") }  // later on it can be a page that Claude has opened
        guard let owner else { return }
        seen = [owner] + seen.filter { !$0.isSameApp(as: owner) }
    }

    /// The person's own.
    var words: String { start.words }
    func isOnlyAsked(asks: Bool) -> Bool { rule.isOnlyAsked(asks: asks) }
    func mayReflex(asks: Bool) -> Bool { rule.mayReflex(asks: asks) }
    func leave(for command: HandCommand, asks: Bool) -> StepLeave { rule.leave(for: command, asks: asks) }
    func onlyLooks(_ command: HandCommand, in context: ActionContext) -> Bool { rule.looking.isOne(command, in: context) }
    /// The person has said yes to a step that was in doubt.
    func wasAllowed() { rule.isAllowed = true }

    func hears(_ words: String) { rule.hears(words) }

    /// What Claude gets with the next turn.
    /// - Parameter isActing: Whether the task has begun to act on the Mac.
    func answer(to wish: PageWish, on look: ScreenLook, isActing: Bool) async -> String {
        guard count < Self.most else { return "Nothing more is read for this answer. Answer with what you have." }
        count += 1
        var place: CGPoint?
        if case let .element(target) = wish {
            place = Self.place(of: target, on: look)
            guard place != nil else { return "That element is not in the list, or the place is on no picture. Nothing was read." }
        }
        let note = await read(wish, at: place, of: await owners(for: look), mayAsk: !isActing)
        if note.hasPage { rule.pages.append(note) }
        return note.text
    }

    /// The app that Claude sees now, then those that it saw before, and then what was in front when the person asked.
    private func owners(for look: ScreenLook) async -> [PageOwner] {
        saw(look)
        let known = look.list.app == nil ? [] : seen
        let asked = await start.owners()
        if rule.title.isEmpty { rule.title = asked.first?.pageTitle ?? "" }
        let more = asked.filter { owner in !known.contains { $0.isSameApp(as: owner) } }
        let all = known + more
        return all.isEmpty ? [.front] : all
    }

    /// "Open Notes and write a summary of this page" is about the page behind Notes. A place can only be in what is in front.
    private func read(_ wish: PageWish, at place: CGPoint?, of owners: [PageOwner], mayAsk: Bool) async -> PageNote {
        var first: PageNote?
        for owner in place == nil ? owners : Array(owners.prefix(1)) {
            let note = await pages.read(wish, of: owner, at: place, mayAsk: mayAsk)
            guard note == .noPage else { return first == nil ? note : note.saying("It is the page that was in front before, not in the app in front now.") }
            first = first ?? note
        }
        return first ?? .noPage
    }

    /// Where Claude saw it.
    private static func place(of target: HandTarget, on look: ScreenLook) -> CGPoint? {
        switch target {
        case let .pixel(pixel): return look.screens.lazy.compactMap { $0.point(of: pixel) }.first
        case .named: return nil
        case let .element(id):
            return look.list.elements.first { $0.id == id }.map { CGPoint(x: $0.frame.midX, y: $0.frame.midY) }
        }
    }
}

extension HandsTurn {
    /// Claude has only read.
    public var hasOnlyRead: Bool { !results.isEmpty && results.allSatisfy(\.isReading) }
    /// Whether nothing has happened on the Mac since the turn before. The pictures are the same ones then.
    public var hasSameLook: Bool { hasOnlyRead || isSecondTry }
}

extension StepResult {
    /// What was read, if it was a wish to read.
    var page: String? { if case let .read(text) = status { text } else { nil } }
    var isReading: Bool { page != nil }
}

extension [StepResult] {
    /// With what the last one of them wanted to read.
    func bringing(_ page: String) -> [StepResult] { dropLast() + [StepResult(number: count, status: .read(page))] }
}
