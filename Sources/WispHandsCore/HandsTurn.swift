/// Everything Claude gets for one turn. `HandsPrompt.message(for:)` writes the text that goes with the pictures.
public struct HandsTurn: Sendable {
    /// Counts from 1.
    public let number: Int
    /// What the user asked for, in their words, and whatever the app puts in front of them.
    public let request: String
    public let look: ScreenLook
    /// How the steps of the turn before went. Empty in the first turn.
    public let results: [StepResult]
    /// The turns of this task so far, for a connection that does not remember them itself.
    public let earlier: [TurnRecord]
    /// Whether those steps were the same as in the turn before that, and nothing has changed either time.
    public let isAgain: Bool
    /// Whether the reply before was an excuse that nobody has heard, see `AnswerNet`.
    public let isSecondTry: Bool
    /// What the person has said to the task since the turn before, in their order.
    public let said: [TheirWords]
    /// Whether the person's own words ask for something that may be too fast to look each time. Only then a reflex may run.
    public var mayReflex = false
    /// Set if those words may be about a game or puzzle with rules. Only then Claude hears of solvers.
    public var solving: SolvingHelp?
    /// How the reflex of the turn before went.
    public var reflex: ReflexReport?

    public init(
        number: Int, request: String, look: ScreenLook, results: [StepResult] = [], earlier: [TurnRecord] = [], isAgain: Bool = false,
        isSecondTry: Bool = false, said: [TheirWords] = []
    ) {
        self.number = number
        self.request = request
        self.look = look
        self.results = results
        self.earlier = earlier
        self.isAgain = isAgain
        self.isSecondTry = isSecondTry
        self.said = said
    }

    /// The same turn with another look, as when a picture is left out. Everything else goes along.
    public func with(_ look: ScreenLook) -> HandsTurn {
        var next = HandsTurn(number: number, request: request, look: look, results: results, earlier: earlier, isAgain: isAgain, isSecondTry: isSecondTry, said: said)
        (next.mayReflex, next.solving, next.reflex) = (mayReflex, solving, reflex)
        return next
    }
}

/// A finished turn, without its pictures and element list: those are out of date. Kept in memory, for this task only.
public struct TurnRecord: Equatable, Sendable {
    public let message: String
    /// The whole reply, "@do" lines included, so that Claude knows what it did.
    public let reply: String

    public init(message: String, reply: String) {
        self.message = message
        self.reply = reply
    }
}

/// How one "@do" line of a reply went.
public struct StepResult: Equatable, Sendable {
    public enum Status: Equatable, Sendable {
        case ok
        case failed(HandsFailure)
        /// A step before it failed, so it was left out.
        case notRun
        /// It was a wish to read, and this is what Claude gets.
        case read(String)
    }

    /// Its place among the "@do" lines of that reply, from 1.
    public let number: Int
    public let status: Status

    public init(number: Int, status: Status) {
        self.number = number
        self.status = status
    }
}

/// Why a step did not happen. Claude reads `note` and tries another way.
public enum HandsFailure: Error, Equatable, Sendable {
    case unreadable
    case gone
    /// Claude has named something that nobody could see yet, and it did not come, or there are several of that name.
    case notThere
    case covered
    case offScreen
    /// The pixel is on a screen of which this turn brought no picture.
    case noPicture
    case dimmed
    /// The thing to press says nothing about itself, and Claude did not say what it does either.
    case noName
    /// A terminal's line may hold more than Wisp typed there, and it cannot be read.
    case unknownLine
    case passwordField
    /// The person only asked something, and Claude wants to act after it has read a page, or wants to do something risky.
    case onlyAsked
    /// An address with something in it for a site that they have not named and that is no link of the page.
    case strangeAddress
    /// The field did not take the focus, so nothing was typed.
    case noFocus
    /// Something else took the focus in the middle of a text.
    case focusLeft
    /// Claude was done, and a field does not hold what was typed into it.
    case notFilledIn
    case noSuchApp
    case noSuchMenu
    case refusedAddress
    case notAnswering
    /// The window that the task worked in is gone, and no step of the task has closed it.
    case windowClosed
    /// It takes the real mouse or keyboard, and those are the person's while the window is not in front.
    case onlyInFront
    /// Its window was in front all the time, but a click has to wait until the mouse rests for a moment.
    case mouseMoves
    /// A pop-up menu would have the keyboard while Claude thinks. To choose from it in one step works.
    case opensMenu
    /// The person's mouse and keyboard had to be given back in the middle of a step.
    case interrupted
    /// It goes to wherever the cursor is, and the person has put it there.
    case theirCursor
    /// The person has copied something since: Wisp neither pastes that nor puts something else in its place.
    case theirClipboard
    /// It would open in the window that the person is using.
    case theirWindow
    /// In that chat the key for a new line sends as well.
    case sentTooEarly
    /// They have said something else in the middle of a text.
    case theySpoke
    /// They have said something else while Wisp asked them about it.
    case notAnswered
    /// Something would go for good that nobody has asked for, and the question about it is turned off.
    case unwantedLoss
    /// A reflex did not begin or broke off. Why, stands in its note.
    case reflex
    /// macOS refused. The string is its reason, without anything from the screen.
    case system(String)

    public var note: String {
        switch self {
        case .unreadable: return "not a valid step line"
        case .gone: return "no longer there"
        case .notThere: return "nothing there is called that, or more than one thing is: look at the list"
        case .covered: return "something is in front of it"
        case .offScreen: return "outside the picture"
        case .noPicture: return "no picture of that screen now, its number is in the note under the picture"
        case .dimmed: return "dimmed"
        case .noName: return "it has no name: send it again, ending with sends, deletes, pays, submits or safe"
        case .unknownLine: return "can't read what is on that line: type the command yourself, or end the step with deletes or safe"
        case .passwordField: return "password field, only the user types there"
        case .onlyAsked: return "they only asked: links, tabs, back, scrolling and a search in their words are all right. Else answer"
        case .strangeAddress: return "that address is neither theirs nor a link of the page: tell them which one you want"
        case .noFocus: return "no text field had the focus, nothing typed"
        case .focusLeft: return "the focus went elsewhere, typed only in part"
        case .notFilledIn: return "a field doesn't hold what you typed: look which one"
        case .noSuchApp: return "no such app"
        case .noSuchMenu: return "no such menu item"
        case .refusedAddress: return "only http, https and mailto addresses open"
        case .notAnswering: return "the app is not answering"
        case .windowClosed: return "your window was closed: don't go on in another one unless you open it"
        case .onlyInFront: return "needs its window in front, and they are busy elsewhere: use ids and typing, or ask them"
        case .mouseMoves: return "they kept moving the mouse, and a click there would disturb them: use an id or a key"
        case .opensMenu: return "its menu would take their keyboard: choose in one step, as in type e7 \"Blue\""
        case .interrupted: return "it had to give the keyboard back, maybe half done: look what is there now, then do less at once"
        case .theirCursor: return "they moved the cursor: place it first, with an id, a click or a key such as cmd+down"
        case .theirClipboard: return "the clipboard is theirs: type the text instead, or ask them"
        case .theirWindow: return "it would open in the window they are using: ask them first"
        case .sentTooEarly: return "the key for a new line sent the first line: tell them, and write the rest without line breaks"
        case .theySpoke: return "they spoke in the middle of it, so only a part of it may be there"
        case .notAnswered: return "not done: Wisp asked them about it, and they said something else instead of yes"
        case .unwantedLoss: return "it loses something for good, and they didn't ask for that: leave it, and tell them"
        case .reflex: return "see below"
        case .system(let reason): return reason
        }
    }

    /// Whether nothing went wrong: they only wanted something else.
    var isTheirWish: Bool { self == .theySpoke || self == .notAnswered }

    /// It would change what the person has in their window now.
    public static let theirTab = HandsFailure.system("that would change the tab they work in: open what you need with open")
    /// A page has got a click that no mouse has made, and looks as before. Some do nothing then, and others show nothing.
    public static let unmoved = HandsFailure.system("the page got it but shows no change: look. If it is still to do, send it again: it goes another way")
    /// An app that is not in front has taken a press or a shortcut, and nothing of it can be seen.
    public static let unseen = HandsFailure.system("the app took it, but no change can be seen: look. Only if it is still to do, send it again")
    public static let wantsNumber = HandsFailure.system("a slider takes only a number, and not each one: look where it is now")
    public static let pageIsBusy = HandsFailure.system("the page is busy or shows a message, so it may be done or not: look first")
    public static let wantsFormat = HandsFailure.system("that field wants a plain number, a date like 2027-03-31 or a time like 14:30")
    /// The browser lets nobody in, and nobody is there to click for real.
    public static func pageIsShut(_ trouble: PageTrouble, in bundleID: String) -> HandsFailure? {
        switch trouble {
        case .settingOff:
            let place = BrowserKind(bundleID: bundleID) == .safari ? "Settings > Developer" : "View > Developer"
            return .system("tell them to go there, or to turn on \(place) > Allow JavaScript from Apple Events")
        case .notAllowed, .notAsked, .unanswered: return .system("macOS doesn't let Wisp use that browser from behind: tell them, and ask them to go there")
        case .refused, .tookTooLong, .otherPage, .noScripts, .failed: return nil
        }
    }

    public static let forMacOSOnly = HandsFailure.system("only macOS gets that shortcut: use open, focus or a menu")
}

/// What ends a task at once, before it is finished.
public enum StopReason: Equatable, Sendable {
    /// Esc, twice in a row.
    case escape
    /// The user said no to a risky step.
    case declined
    /// The user did not answer the question before a risky step in time.
    case unanswered
    /// A Stop button, a new question, a locked screen or quitting.
    case app
}

/// How a task ended. A failed connection is thrown instead.
public enum HandsOutcome: Equatable, Sendable {
    /// Claude only talked or drew, in the first turn or after some steps. A question back to the user is this as well.
    case answered
    /// The text was already handed to `HandsStage.hear`.
    case done(String)
    case stopped(StopReason)
    case gaveUp(HandsLimit)
}

public enum HandsLimit: Equatable, Sendable {
    case turns, time
    /// The person kept using the very window that the task works in.
    case busy
    /// Too many turns in a row in which a step failed.
    case failures
    /// The same steps again and again, and nothing on the screen has changed.
    case circles
}

/// Limits on one task.
public struct HandsLimits: Equatable, Sendable {
    public static let standard = HandsLimits()

    public let turns: Int
    /// Waiting for the user's yes does not count.
    public let time: Duration
    public let stepsPerTurn: Int
    public let failedTurnsInARow: Int
    /// How often in a row the same steps may change nothing, after the first time. Claude is told each time.
    public let sameInARow: Int
    /// How many turns may end in a row because the person used the window, without a step in between.
    public let disturbedTurnsInARow: Int
    /// How old a list from `HandsLoop.lookAhead` may be. Wisp has the words at most 2.5 s after the end of the question, and the pictures
    /// soon after.
    public let lookAge: Duration
    /// How long the question before a risky step waits for an answer.
    public let answer: Duration
    /// How long a step waits until the person's hands rest, and a task until they are done in its window.
    public let patience: Duration

    public init(
        turns: Int = 30, time: Duration = .seconds(300), stepsPerTurn: Int = 25, failedTurnsInARow: Int = 3, sameInARow: Int = 2,
        disturbedTurnsInARow: Int = 3, lookAge: Duration = .seconds(10), answer: Duration = HandsTiming.confirm, patience: Duration = HandsTiming.patience
    ) {
        self.turns = turns
        self.time = time
        self.stepsPerTurn = stepsPerTurn
        self.failedTurnsInARow = failedTurnsInARow
        self.sameInARow = sameInARow
        self.disturbedTurnsInARow = disturbedTurnsInARow
        self.lookAge = lookAge
        self.answer = answer
        self.patience = patience
    }
}
