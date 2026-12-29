import CoreGraphics

/// What Claude wants to read of the web page, from a line such as "@do read page". It is no `HandCommand`, because reading changes nothing
/// on the Mac: it never gets to the hands, turns nothing on and asks nobody. The reply ends with it, and the next turn brings the page.
public enum PageWish: Equatable, Sendable {
    /// Its text with headings, links, lists and tables, also what is not in view.
    case text
    /// The parts of its text that are about something.
    case passages(about: String)
    /// Its code, as deep as fits.
    case code
    /// The code and the layout of one element, and of what is around it.
    case element(HandTarget)
    /// The same for one with this name or text.
    case named(String)
}

/// Whose page it is.
public enum PageOwner: Equatable, Sendable {
    /// The app in front.
    case front
    /// The one that was in front when the question was asked.
    case process(Int32)
    /// The one that a task works in or that a question is about, with the window that Claude saw.
    case app(FrontApp)

    /// Whether a window with this title still shows what Claude saw. They may have gone to another tab since.
    public func isStill(inWindow title: String) -> Bool {
        guard case let .app(app) = self else { return true }
        return FrontApp(name: app.name, bundleID: app.bundleID, window: title).showsSame(as: app)
    }

    /// What the page in a browser is called. Nil for every other app: its title can be somebody's name.
    var pageTitle: String? {
        guard case let .app(app) = self, RiskJudge.isBrowser(ActionContext(app: app)) else { return nil }
        return app.window
    }

    func isSameApp(as other: PageOwner) -> Bool {
        guard case let .app(app) = self, case let .app(other) = other else { return self == other }
        return app.isSame(as: other)
    }
}

/// Reads pages for Claude. Changes nothing, shows nothing, and answers in any case, so an answer never waits for it for good.
public protocol PageReading: Sendable {
    /// - Parameters:
    ///   - place: Where the element is that `wish` is about, in Quartz points. Nil if it names none.
    ///   - mayAsk: Whether macOS may ask the person if Wisp may use their browser. Not while a task goes on: they are busy with something else then.
    func read(_ wish: PageWish, of owner: PageOwner, at place: CGPoint?, mayAsk: Bool) async -> PageNote
    /// Another answer begins, and what the person was to be told with the last one may not have been said.
    func answerBegins()
    /// The person has heard all of the answer.
    func answerWasHeard()
}

extension PageReading {
    public func answerBegins() {}
    public func answerWasHeard() {}
}

/// For tests, and for a Mac that cannot be read.
public struct NoPages: PageReading {
    public init() {}
    public func read(_ wish: PageWish, of owner: PageOwner, at place: CGPoint?, mayAsk: Bool) -> PageNote { .noPage }
}
