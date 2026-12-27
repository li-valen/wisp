import CoreGraphics

/// The pages that Claude reads for one answer.
@MainActor
final class TaskReading {
    /// So that an answer cannot go on reading for good.
    static let most = 6

    private let pages: any PageReading
    private let isOnlyQuestion: Bool
    private var count = 0
    /// Whether Claude has anything of a page in this answer.
    private var hasPage: Bool

    init(_ pages: any PageReading, _ settings: HandsSettings) {
        (self.pages, isOnlyQuestion, hasPage) = (pages, settings.isOnlyQuestion, settings.hasPage)
    }

    /// Whether steps still count. Somebody who only asks wants nothing done, so after a page was read a step could only be the page's wish.
    var mayStep: Bool { !hasPage || !isOnlyQuestion }

    /// What Claude gets with the next turn.
    func answer(to wish: PageWish, on look: ScreenLook) async -> String {
        guard count < Self.most else { return "Nothing more is read for this answer. Answer with what you have." }
        count += 1
        var place: CGPoint?
        if case let .element(target) = wish {
            place = Self.place(of: target, on: look)
            guard place != nil else { return "That element is not in the list, or the place is on no picture. Nothing was read." }
        }
        let note = await pages.read(wish, of: look.list.app.map(PageOwner.app) ?? .front, at: place)
        hasPage = hasPage || note.hasPage
        return note.text
    }

    /// Where Claude saw it.
    private static func place(of target: HandTarget, on look: ScreenLook) -> CGPoint? {
        switch target {
        case let .pixel(pixel): return look.screens.lazy.compactMap { $0.point(of: pixel) }.first
        case let .element(id):
            return look.list.elements.first { $0.id == id }.map { CGPoint(x: $0.frame.midX, y: $0.frame.midY) }
        }
    }
}

extension HandsTurn {
    /// Whether nothing has happened on the Mac since the turn before: Claude has only read. The pictures are the same ones then.
    public var hasOnlyRead: Bool { !results.isEmpty && results.allSatisfy(\.isReading) }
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
