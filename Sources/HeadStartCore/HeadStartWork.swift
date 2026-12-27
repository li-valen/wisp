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

/// What the app does for `HeadStart`. Only `ask` sends anything of the user's, and it is only called when the rules in
/// `HeadStartMachine` allow it. None of these may prompt.
@MainActor
public protocol HeadStartWork: AnyObject {
    /// The pictures and the element list, taken side by side.
    associatedtype Look: Sendable

    /// Whether the connection that is on takes early requests: the API key does. The Claude plan's process does not, because it
    /// would remember the wrong ones.
    var canGuess: Bool { get }
    /// The apps that may be brought forward early, or none if Wisp may not do things. Asked at every press, so keep it ready.
    var apps: [AppName] { get }
    /// How many keys were pressed since the Mac started, modifiers not included. Another one means another app's shortcut.
    var keyPresses: UInt32 { get }
    func mark() -> ScreenMark
    /// Opens the connection without sending the key or any content.
    func openConnection()
    /// Looks up which displays there are, for the looks to come. Takes no picture.
    func findDisplays()
    func warmVoice()
    /// Looks at the screen for a new question, so its elements are numbered from 1. What the numbers of any other look mean
    /// must not change with that: the answer before may still be acting on them. That is up to `adopt(_:)`.
    func look() async throws -> Look
    /// Whether nothing on the screen has changed by itself from one look to the other. False when that cannot be told.
    func showsSame(_ earlier: Look, _ later: Look) async -> Bool
    /// The answer is about this look, so the element numbers in it are the ones to act on. Called once for each answer, right
    /// before it is handed over.
    func adopt(_ look: Look) async
    /// Asks Claude and hands on what comes. Returns when the reply is complete. Cancelling the task ends the request. It must
    /// not try again by itself: the question itself does.
    func ask(_ words: String, with look: Look, hear: @escaping @MainActor (ReplyNews) -> Void) async throws
    func meaning(of error: any Error) -> AskFailure
    /// About how many tokens that request takes in, for when the API does not get to say.
    func estimatedTokens(for words: String, with look: Look) -> Int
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
