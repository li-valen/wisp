/// The time, so that tests can move it by hand.
@MainActor
public protocol HeadStartClock: AnyObject {
    var now: Moment { get }
    /// Throws `CancellationError` if the task is cancelled.
    func sleep(until moment: Moment) async throws
}

@MainActor
public final class SystemClock: HeadStartClock {
    private static let tolerance: Duration = .milliseconds(5)
    private let start = ContinuousClock.now

    public nonisolated init() {}

    public var now: Moment { moment(of: .now) }

    public func moment(of instant: ContinuousClock.Instant) -> Moment { start.duration(to: instant) }

    public func sleep(until moment: Moment) async throws {
        try await Task.sleep(until: start + moment, tolerance: Self.tolerance, clock: .continuous)
    }
}

/// One piece of news from a request.
public enum ReplyNews: Equatable, Sendable {
    case text(String)
    /// What the API has counted for this request so far.
    case tokens(TokenCount)
}

/// What an error from an early request says.
public enum AskFailure: Equatable, Sendable {
    /// The connection failed. Asking again may work.
    case connection
    /// The API takes nothing more for now: too many requests, too much load, no credit. Early requests would only be in the
    /// way of the real ones.
    case turnedAway
    /// Claude has answered, and declined. Asking again would only cost the same once more.
    case answer
}

/// What may be done early for the words so far. Words go on, so a no can also mean "not yet".
public struct EarlyLeave: Equatable, Sendable {
    public static let all = EarlyLeave(mayAsk: true, mayOpen: true)
    public static let none = EarlyLeave(mayAsk: false, mayOpen: false)

    /// False while they are, or can still become, something that the app answers by itself. Claude never hears of that.
    public let mayAsk: Bool
    /// Whether an app that they name may be opened.
    public let mayOpen: Bool

    public init(mayAsk: Bool, mayOpen: Bool) {
        self.mayAsk = mayAsk
        self.mayOpen = mayOpen
    }
}

/// What the app does for `HeadStart`. Only `ask` sends anything of the user's, and it is only called when the rules in
/// `HeadStartMachine` allow it. None of these may prompt.
@MainActor
public protocol HeadStartWork: AnyObject {
    /// The pictures and the element list, taken side by side, and whatever else a question is about.
    associatedtype Look: Sendable
    /// A question to the last word, just as it goes out.
    associatedtype Request: Equatable, Sendable

    /// Whether the connection that is on takes early requests.
    var canGuess: Bool { get }
    /// Whether `HeadStart.settled` is called once nothing more is on its way. Asked once in a hold. Then nothing goes out before that, because the words so far
    /// often lack the last ones, which only come after the release.
    var tellsSettled: Bool { get }
    /// The apps that may be brought forward early, or none if the app may not do things. Asked once in a hold, and only when the
    /// words begin with opening something.
    var apps: [AppName] { get }
    /// How many keys were pressed since the Mac started, modifiers not included. Another one means another app's shortcut.
    var keyPresses: UInt32 { get }
    /// Must do nothing: the words go on.
    func leave(for words: String) -> EarlyLeave
    func mark() -> ScreenMark
    /// Opens the connection without sending the key or any content.
    func openConnection()
    /// Looks at the screen for a new question, so its elements are numbered from 1. What the numbers of any other look mean
    /// must not change with that: the answer before may still be acting on them. That is up to `adopt(_:)`.
    func look() async throws -> Look
    /// Whether nothing on the screen has changed by itself from one look to the other. False when that cannot be told.
    func showsSame(_ earlier: Look, _ later: Look) async -> Bool
    /// The answer is about this look, so the element numbers in it are the ones to act on. Called once for each answer, right
    /// before it is handed over.
    func adopt(_ look: Look) async
    /// The question as it would go out now, with the pictures of `look` and everything else as it is in `now`. Must change nothing
    /// anywhere, because the question may never be asked.
    func request(for words: String, with look: Look, asOf now: Look) async throws -> Request
    /// Claude is about to be asked early: the words have rested, and nothing speaks against them. Only what nobody would mind may begin with it.
    func willAsk(_ words: String)
    /// Asks Claude and hands on what comes. Returns when the reply is complete. Cancelling the task ends the request. It must
    /// not try again by itself: the question itself does.
    func ask(_ request: Request, hear: @escaping @MainActor (ReplyNews) -> Void) async throws
    /// This request was asked and is of no use. Its task is cancelled already. Nothing of it may be left, neither with Claude nor here.
    func takeBack(_ request: Request)
    func meaning(of error: any Error) -> AskFailure
    /// About how many tokens that request takes in, for when the API does not get to say.
    func estimatedTokens(for request: Request) -> Int
    /// Returns once the app is in front and shows a window. Opens it if it is not running. Cancelled before that, it must not
    /// open it any more.
    func bringForward(_ app: AppName) async throws
}

/// Something that went wrong ahead of time. The question itself goes on without it, and reports it if it happens again. Log at
/// most the kind of the error, never its text.
public enum HeadStartTrouble {
    case look(any Error)
    case guess(any Error)
    case app(any Error)
}

public extension HeadStartWork {
    var tellsSettled: Bool { false }
    func willAsk(_ words: String) {}
}
