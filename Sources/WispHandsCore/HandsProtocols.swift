import CoreGraphics

// The parts `HandsLoop` works with. The loop is the only one that calls them, except for `EventPosting`, which belongs to
// `InputGate`.

/// Claude, over whichever connection is on.
public protocol HandsBrain: Sendable {
    /// Streams the reply to one turn. Cancelling the task that reads it, or dropping the stream, cancels the question. Ends with
    /// `ReplyCutOff` when the reply got too long.
    func reply(to turn: HandsTurn) async throws -> AsyncThrowingStream<String, Error>
}

/// Takes pictures of the screens, without Wisp's own windows.
public protocol PictureTaking: Sendable {
    /// Of every screen, the one with the pointer first, or of one screen by its number. Numbers never change during a task.
    func pictures(of screen: Int?) async throws -> [HandsPicture]
    /// Of one screen with nothing in it but this window, whatever lies over it. Everything has the place that it has on the screen. None if the
    /// window is not found, and never the whole screen instead.
    /// - Parameter window: The window server's number.
    func pictures(of screen: Int, only window: Int) async throws -> [HandsPicture]
    /// Throws if the person has ended the recording, which is as good as Stop. Only asked when no picture of a whole screen is due.
    func isStillAllowed() async throws
}

extension PictureTaking {
    public func isStillAllowed() async throws {}
    public func pictures(of screen: Int, only window: Int) async throws -> [HandsPicture] { [] }
}

/// Lists what can be acted on, and checks a target right before it is used. It works off the main thread.
public protocol ElementListing: Sendable {
    /// Forgets the elements of the last task and starts numbering at 1 again.
    func begin() async
    /// The front window, within `ListLimits`. An app that cannot be read gives an empty list, not an error.
    func read() async throws -> ElementList
    /// Like `read()`, but the numbers go on meaning what they did until `adopt(_:)` gets the list. So it can be called while
    /// steps still run, and for a question that may never be asked. `isNew`: for another question, which starts at 1 again.
    func preview(isNew: Bool) async throws -> ElementList
    /// Claude's next steps are about this list, so from now on numbers mean what they do in it, and `aim` compares with it.
    func adopt(_ list: ElementList) async
    /// Finds where the command acts and what is there now. Throws `HandsFailure` when it must not or cannot run.
    func aim(_ command: HandCommand, on screens: [ScreenFrame]) async throws -> Aim
    /// The one control in the window of the task that is called this and that the command can use, as it is now. Throws `HandsFailure.notThere`, also if there
    /// are several, and `.dimmed`. Claude never saw it, so it may turn into something else: `aim` compares it with what it was a moment ago.
    func number(of name: String, for command: HandCommand) async throws -> ElementID
    /// The app that the person has in front: its name, bundle id and process, and since when. Asks that app for nothing. Nil when it is not known, as
    /// while an app quits. A listing that wraps another one passes this and everything below on. None of it has a default here, or nobody would notice
    /// if one does not: those that the tests need are in Tests/WispHandsFakes.
    func inFront() async -> FrontApp?
    /// The app and window that the task works in, with title and frame. Without a task it is what is in front.
    func workplace() async -> FrontApp?
    /// From now on the list, aims, keys and text are about this app, whatever comes to the front. Without a window number about the window
    /// that it names as focused now. Nil ends it.
    func work(in app: FrontApp?) async
    /// How the window that the task works in can be reached. Cheap enough for every step.
    func sight() async -> Sight
    /// The same, as somebody has found it a moment ago. That costs the app no question, for whoever only wants to know which way to look.
    func lastSight() async -> Sight
    /// Whether what the person types and clicks goes to that window right now, and not to another one or to Wisp.
    func isUsed() async -> Bool
    /// Whether a picture of that window would show what is there now. An app may sleep while others cover its window, so this wakes it first.
    /// Without that the picture would be as old as the moment in which it was covered, and say nothing about it.
    func canBeSeen() async -> Bool
    /// Whether the person was in the app that the task works in since then.
    func hasVisited(since moment: ContinuousClock.Instant) async -> Bool
    /// Whether they have typed something in the window of the task since then, and are somewhere else by now.
    func hasTyped(since moment: ContinuousClock.Instant) async -> Bool
    /// The number of the window that this app names as the one with its keys. That can be another one than the task's. Nil when nobody can say.
    func namedWindow() async -> Int?
    /// The person has put another tab in front in the window of the task. True if the task goes on in its own one, behind that and out of their way.
    func staysInTab() async -> Bool
    /// Whether it matters what a step sets off: for the question before a risky one, and in every task, because Wisp says afterwards what cannot be taken back.
    /// If not, `aim` leaves out what only that needs.
    func judges(_ asksBeforeRisky: Bool) async
    /// The first step is about to be aimed. Some apps only show then what is in their windows.
    func taskBegins() async
}

/// Carries out one command. Posts only through the gate, and checks it before everything else it does.
public protocol HandsActing: Sendable {
    /// Returns once the command is carried out, not once the screen has reacted. For `open` and `focus` that is when the
    /// app is in front. Throws `HandsFailure`, `HandsStopped` or `CancellationError`. Never gets `wait` or `done`: those are
    /// the loop's.
    func perform(_ command: HandCommand, aim: Aim, through gate: InputGate) async throws -> HandsEffect
    /// The same for somebody who may be busy with something else. Whoever wraps other hands passes on this and everything below.
    /// - Parameter mayTakeFront: For `open` and `focus`, whether the app may come forward and stay there. For all others, whether the person's
    ///   hands are at rest, so that their mouse, keyboard and front may be borrowed for a moment. Without that it throws `NeedsHands` where it
    ///   needs them.
    func perform(_ command: HandCommand, aim: Aim, mayTakeFront: Bool, through gate: InputGate) async throws -> HandsEffect
    /// A step has brought an app forward, and the person was in this one: they get it back. With the number of a window, they were in that one, and
    /// another one of the same app has come up: then it gets its keys back.
    func giveFront(to app: FrontApp) async
    /// From now on keys that are sent to the app of the task land in its window. False if that is not possible because the person uses another one of the
    /// same app.
    func takeKeys(through gate: InputGate) async throws -> Bool
    /// Brings the window of the task to the front, because the person wants to see it. It stays there.
    func comeForward() async
    /// Has a page that is not in front scroll until the element is in sight. False if that is not possible, and then nothing has changed.
    func bringIntoSight(_ element: ElementID, through gate: InputGate) async throws -> Bool
    /// Whoever gets a step besides the app that it is for: the windows at its places are on top there, whoever is in front, and the keyboard can
    /// be in another app's panel. Nobody while the window of the task is not in front, because then a step is sent to its app alone. Nil when
    /// that cannot be found out.
    func others(reachedBy command: HandCommand, at aim: Aim) async -> [FrontApp]?
    /// The first step is about to be done. From here on an app that comes up by itself in the middle of a word of the person's goes back at once.
    /// - Parameters:
    ///   - moment: What they typed until then was the question.
    ///   - onReturn: Hears which app that was, by its process, and when it had come.
    func taskBegins(at moment: ContinuousClock.Instant, onReturn: @escaping @Sendable (Int32, ContinuousClock.Instant) -> Void) async
    /// All of it is over. Each app in which Wisp has used another window gives its keys back to the one that had them.
    func taskEnds() async
}

/// The step needs the person's mouse, keyboard or front, and nothing of it has arrived anywhere yet. So it may be done another way, or later.
public struct NeedsHands: Error, Equatable, Sendable {
    public init() {}
}

/// Keeps the window of a task painting while others cover it. macOS lets an app sleep once nobody can see its window: a browser then neither
/// scrolls nor paints, and what it says about its page stays as it was.
public protocol WindowWaking: Sendable {
    /// By the window server's number. Returns once the app is awake, at once if it was. False if it may go on sleeping.
    func wake(_ window: Int) async -> Bool
    /// Nothing has to be kept awake any more.
    func rest() async
}

/// For tests, and where nothing may be captured.
public struct NoWaking: WindowWaking {
    public init() {}
    public func wake(_ window: Int) async -> Bool { false }
    public func rest() async {}
}

/// What is known about the screen once a command is carried out.
public enum HandsEffect: Equatable, Sendable {
    /// The next step can go on from here.
    case done
    /// This process has opened it, and the next step can go on there: in the window with that number, or without one in the window that it names now.
    case opened(Int32, window: Int? = nil)
    /// Something was opened, but nothing of it is there yet: an app that lives in the menu bar, or a page the server has not
    /// sent. The next step would hit what was there before, so Claude looks first. With the process that will show it and the window, if that is known.
    case notInSight(Int32?, window: Int? = nil)
}

/// Knows when the screen has reacted, from the events macOS sends, not by comparing pictures.
public protocol ScreenSettling: Sendable {
    /// Starts to listen. Call it before the first command, so that no event is missed.
    func begin() async
    /// Returns as soon as the screen is quiet after what was done last, and at the latest after `HandsTiming`'s limit.
    func settle(_ moment: SettleMoment) async throws
    /// When the app in front last reported a change. Now, if it cannot be heard, so that no early look is trusted.
    func lastChange() async -> ContinuousClock.Instant?
    func end() async
}

extension ScreenSettling {
    public func lastChange() async -> ContinuousClock.Instant? { .now }
}

public enum SettleMoment: Equatable, Sendable {
    /// Before the next command of the same reply.
    case after(HandCommand)
    /// Before the next look.
    case endOfTurn
    /// The same if the reply ends with a wait without a number.
    case endOfWait
}

/// Watches for Esc while a task is acting, and never at other times.
@MainActor
public protocol StopWatching: AnyObject {
    /// Throws when macOS does not let Wisp listen. Wisp must not act then: the user could not stop it.
    func start(_ onStop: @escaping @MainActor (StopReason) -> Void) throws
    func stop()
}

/// What a task waits for while the person goes on with their own work.
public enum HandsWait: Equatable, Sendable {
    /// They use the window that the task works in.
    case window
    /// A step needs their mouse and keyboard for a moment.
    case hands
}

/// What the user sees and hears.
@MainActor
public protocol HandsStage: AnyObject {
    /// The next piece of the reply without its "@do" lines, for the canvas splitter and then the voice.
    func hear(_ text: String)
    /// All of a reply so far that may still be an excuse, so that nobody hears it yet. Nil once it was one, and then nobody ever does.
    func holdsBack(_ text: String?)
    /// Whether nothing more of this answer is for now, although steps were in it: the rest waits until the user asks for it. The task then
    /// ends with this reply.
    var isHoldingBack: Bool { get }
    /// The reply of one turn is complete, so nothing more belongs to its last line.
    func replyEnded()
    /// Called before the first step of a task, and before Wisp looks where it goes. Whatever of Wisp's has the keyboard goes, unless the person is
    /// typing there: then what Wisp types is sent to the app of the task alone. Never called for an answer without steps.
    func willAct() async
    /// A step did not happen, and Claude is told why.
    func stepFailed(_ failure: HandsFailure)
    /// Called before each command. Flies the companion to `aim.point`, if there is one, and returns when it is there.
    /// The loop goes on after `HandsTiming.flight` in any case.
    func approach(_ aim: Aim, for command: HandCommand) async
    /// Asks before a risky step. False for no, for no answer in time and when the task is cancelled.
    func confirm(_ question: RiskQuestion) async -> Bool
    /// The same. `question.isCovered` says that they cannot see what they would allow, and `show` brings it to the front.
    func confirm(_ question: RiskQuestion, show: @escaping @MainActor () async -> Void) async -> Bool
    /// The person's mouse and keyboard are lent to this step now, or no longer. Meanwhile no window of Wisp's may take a click or a key. Returns once
    /// macOS knows that.
    func lends(_ isLending: Bool, for aim: Aim) async
    /// The task waits for the person, already for a while. Nil once it goes on.
    func waits(for wait: HandsWait?)
    /// The task is over, and what it has opened is not in front of the person: behind that, on another desktop, or hidden.
    func isOutOfSight(_ app: String, _ sight: Sight)
    /// An app has come up by itself, such as a call, while they were typing, and lies behind their window again.
    func wentBack(_ app: Int32)
    /// A program of Claude's acts by itself from here on, in that window, in Quartz points. Nobody waits for this.
    func reflexBegins(_ words: String, at window: CGRect?)
    func reflexEnded(_ report: ReflexReport)
    /// The task is over, and what they had on the clipboard is gone, although they have not asked for that.
    func hasReplacedClipboard()
}

extension HandsStage {
    public func holdsBack(_ text: String?) {}
    public func willAct() async {}
    public func stepFailed(_ failure: HandsFailure) {}
    public var isHoldingBack: Bool { false }
    public func waits(for wait: HandsWait?) {}
    public func isOutOfSight(_ app: String, _ sight: Sight) {}
    public func wentBack(_ app: Int32) {}
    public func hasReplacedClipboard() {}
    public func reflexBegins(_ words: String, at window: CGRect?) {}
    public func reflexEnded(_ report: ReflexReport) {}
    public func confirm(_ question: RiskQuestion, show: @escaping @MainActor () async -> Void) async -> Bool { await confirm(question) }
    public func lends(_ isLending: Bool, for aim: Aim) async {}
}

/// How long things may take. Everything here is time the user waits.
public enum HandsTiming {
    /// The longest flight to a target while acting. It mostly hides behind Claude writing the next line.
    public static let flight: Duration = .milliseconds(160)
    /// Without an answer to `confirm` by then the step is left out, and the task ends. Long, because they may be busy somewhere else.
    public static let confirm: Duration = .seconds(120)
    /// How long an app may take to come to the front.
    public static let launch: Duration = .seconds(8)
    /// How long a page or folder may take to show up in an app that was already there.
    public static let page: Duration = .seconds(3)
    /// How long a field may take to get the focus after a click on something like "Reply". Waiting for it is much quicker than
    /// another turn.
    public static let field: Duration = .milliseconds(1500)
    /// How long before a step something that the person did can still be what brings another app up.
    public static let before: Duration = .milliseconds(500)
    /// How long after a step an app that comes to the front still comes from it.
    public static let effect: Duration = .seconds(2)
    /// How long macOS may take to tell that the desktop has changed, once another app is in front because of it. Not measured.
    public static let desktop: Duration = .milliseconds(150)
    /// How long something that Claude has named may take to show up, counted from the last change that the app has reported, and in all.
    public static let toCome: (quiet: Duration, limit: Duration) = (.milliseconds(1500), .seconds(4))
    /// How long the person has to have touched nothing before Wisp borrows their mouse, keyboard or front.
    public static let rest: Duration = .seconds(1)
    /// The same for a click or a scroll in the window that is in front anyway.
    public static let shortRest: Duration = .milliseconds(150)
    /// The same, once they have come between again and again.
    public static let longRest: Duration = .seconds(3)
    /// How long a step waits for that, and a task for somebody who uses its window.
    public static let patience: Duration = .seconds(60)
    /// Whoever has touched nothing for that long is not what a step waits for. Typing may be protected all day, as by a terminal.
    public static let noUse: Duration = .seconds(5)
    /// Until Wisp says that it waits.
    public static let waitNote: Duration = .seconds(3)
    /// How long the window of a task may take to come to the front when it is borrowed.
    public static let front: Duration = .milliseconds(500)
    /// How long a window may take to come up in the very app that the person uses, while their keys are held.
    public static let newWindow: Duration = .milliseconds(250)
    /// How long an app that did not come forward in time may still do it.
    public static let late: Duration = .seconds(5)
    /// The same for one that has to start and has not come up yet. Only somebody who is typing then gets their front back.
    public static let start: Duration = .seconds(60)
    /// Whoever has typed a letter within that time is in the middle of a text.
    public static let typing: Duration = .seconds(2)
    /// How long a pop-up button may take to show its menu.
    public static let menu: Duration = .milliseconds(250)
    /// How long an app gets to take in the last event before the front is given back.
    public static let afterLoan: Duration = .milliseconds(50)
    /// One call to an app through accessibility.
    public static let accessCall: Duration = .milliseconds(250)

    /// How long it has to be quiet to count as settled, and when to go on regardless.
    public static func settle(_ moment: SettleMoment) -> (quiet: Duration, limit: Duration) {
        switch moment {
        case .after(.type), .after(.scroll), .after(.done), .after(.wait(.some)):
            return (.milliseconds(20), .milliseconds(200))
        case .after(.open), .after(.focus):
            return (.milliseconds(120), .seconds(3))
        case .after(.click), .after(.key), .after(.drag), .after(.menu):
            return (.milliseconds(60), .milliseconds(600))
        case .after(.wait(.none)), .endOfWait:
            return (.milliseconds(300), .seconds(10))
        case .endOfTurn:
            return (.milliseconds(120), .milliseconds(1500))
        }
    }
}
