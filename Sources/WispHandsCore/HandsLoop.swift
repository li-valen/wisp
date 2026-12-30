import Foundation
/// Answers one request at a time: asks Claude, carries out the "@do" lines while the reply is still being written, looks
/// again, and goes on until the task is over. Questions with nothing to do go through it as well.
@MainActor
public final class HandsLoop {
    private let parts: HandsParts
    /// Counts from the next task on.
    public var settings: HandsSettings
    /// Opens Wisp's connection again when Claude was not needed for a while. Sends nothing of the user's.
    public var openConnection: @MainActor () -> Void = {}
    /// What reads web pages, when Claude asks for one.
    public var pages: any PageReading = NoPages()
    private let limits: HandsLimits
    private let mark: StepMark
    private let prepare: @Sendable () -> Void
    private var current: HandsTask?
    private var ahead: (list: EarlyList, since: ContinuousClock.Instant)?

    public init(
        brain: any HandsBrain, pictures: any PictureTaking, listing: any ElementListing, hands: any HandsActing,
        settling: any ScreenSettling, watcher: any StopWatching, stage: any HandsStage, poster: any EventPosting, person: Person = .away,
        rest: HandsRest = HandsRest(), reflexes: any ReflexRunning = NoReflexes(), settings: HandsSettings, limits: HandsLimits = .standard, mark: StepMark = .ofThisLaunch,
        prepare: @escaping @Sendable () -> Void = {}
    ) {
        parts = HandsParts(
            brain: brain, pictures: pictures, listing: listing, hands: hands, settling: settling, watcher: watcher,
            stage: stage, poster: poster, person: person, rest: rest, reflexes: reflexes
        )
        self.settings = settings
        self.limits = limits
        self.mark = mark
        self.prepare = prepare
    }

    /// Without the brain, the pictures and the stage, which are Wisp's own. `mark` has to be the one in the instructions.
    public convenience init(
        brain: any HandsBrain, pictures: any PictureTaking, stage: any HandsStage, tools: HandsTools,
        settings: HandsSettings, limits: HandsLimits = .standard, mark: StepMark = .ofThisLaunch
    ) {
        self.init(
            brain: brain, pictures: pictures, listing: tools.listing, hands: tools.hands, settling: tools.settling,
            watcher: tools.watcher, stage: stage, poster: tools.poster, person: tools.person, rest: tools.rest, reflexes: tools.reflexes, settings: settings,
            limits: limits, mark: mark, prepare: tools.prepare
        )
    }

    /// Call it when the user begins to ask: some apps need a moment before their window can be read. Returns at once.
    public func getReady() { prepare() }

    /// Whether a task has begun to act on the Mac, and not only to talk.
    public var isActing: Bool { current?.isActing ?? false }

    /// The app and window in front now. Nil when that is not known.
    public func inFront() async -> FrontApp? { await parts.listing.inFront() }

    /// Returns once a task that may just be ending has let go of the watcher and the keys.
    public func isOver() async { await current?.isOver() }

    /// Reads the list of the front window ahead of time. Call it when the user finishes asking, together with taking the
    /// pictures: both then show the same moment. The question never waits for it. If it is not here by then, Claude does without, and
    /// gets one with the next turn. Stops a task that is still running. Nothing has to be undone if no question comes of it.
    @discardableResult
    public func lookAhead() -> EarlyList {
        let earlier = current
        earlier?.stop.halt(.app)
        let list = readList(after: earlier)
        use(list)
        return list
    }

    /// The same for a question that may never be asked. It stops nothing, and counts once `use(_:)` gets it.
    public func peek() -> EarlyList { readList(after: nil) }

    private func readList(after earlier: HandsTask?) -> EarlyList {
        let listing = parts.listing
        return EarlyList {
            await earlier?.isOver()
            return try await listing.preview(isNew: true)
        }
    }

    /// The next question is about this list.
    public func use(_ list: EarlyList) { ahead = (list, .now) }

    /// The pictures that go with the list of `lookAhead` are of these screens. Then it can be written for Claude ahead of time, too.
    public func expect(_ screens: [ScreenFrame]) { ahead?.list.screens = screens }

    /// What Claude would get for the first turn, if `run` were called now with this list. Changes nothing.
    public static func firstTurn(_ request: String, pictures: [HandsPicture], list: EarlyList?, mayReflex: Bool = false, solving: SolvingHelp? = nil) -> HandsTurn {
        var turn = HandsTurn(number: 1, request: request, look: list?.look(with: pictures) ?? .withoutList(pictures))
        (turn.mayReflex, turn.solving) = (mayReflex, solving)
        return turn
    }

    /// `pictures` are of every screen, taken when the user finished asking. A task that is still running is stopped first.
    /// Throws what went wrong with the connection, the pictures or the permissions, and `CancellationError` if the caller
    /// was cancelled. Everything is let go of and switched off by the time it returns.
    ///
    /// Without `canAct` it is an answer that must only talk and draw. Claude then gets no list, and a step that it writes all the same
    /// is left out without a word. `page` says what the question has to do with web pages.
    public func run(
        _ request: String, pictures: [HandsPicture], canAct: Bool = true, page: PageStart = PageStart()
    ) async throws -> HandsOutcome {
        let earlier = current
        earlier?.stop.halt(.app)
        let task = HandsTask(
            parts: parts, settings: settings, limits: limits, mark: mark, canAct: canAct, reading: TaskReading(pages, page),
            openConnection: openConnection
        )
        current = task
        defer { if current === task { current = nil } }
        let ahead = takeAhead()
        let work = task.begin(request, pictures: pictures, list: ahead?.list, takenAt: ahead?.since ?? .now, after: earlier)
        let stop = task.stop
        let outcome = try await withTaskCancellationHandler {
            try await work.value
        } onCancel: {
            stop.halt(.app)
        }
        // Being cancelled is not an answer to the question.
        if outcome == .stopped(.app) { try Task.checkCancellation() }
        return outcome
    }

    /// The list of `lookAhead`, once, and only if it belongs to this question.
    private func takeAhead() -> (list: EarlyList, since: ContinuousClock.Instant)? {
        defer { ahead = nil }
        return ahead.flatMap { $0.since.duration(to: .now) <= limits.lookAge ? $0 : nil }
    }

    /// The person says something to the task that goes on. What Claude is writing for it ends at once, and so do steps that have not begun. Claude looks again
    /// and gets the words with that.
    /// - Parameter settings: What these words ask for. It is added to what they wanted before.
    /// - Returns: False if no task acts any more. Then it is a question of its own.
    /// - Parameter canWait: Until the program that plays now is over.
    public func hear(_ words: TheirWords, _ settings: HandsSettings, canWait: Bool = false) -> Bool { current?.hear(words, settings, canWait: canWait) ?? false }

    /// Once this returns, nothing is held down and nothing more is posted. Without a task it does nothing.
    public func stop(_ reason: StopReason) {
        current?.stop.halt(reason)
    }
}

/// What acts on the Mac and looks at it. `HandsTools.mac()` in WispHands makes the real ones, tests bring their own.
public struct HandsTools {
    public let listing: any ElementListing
    public let hands: any HandsActing
    public let settling: any ScreenSettling
    public let watcher: any StopWatching
    public let poster: any EventPosting
    /// Whoever uses the Mac meanwhile.
    public let person: Person
    /// Turn it on while they talk to Wisp.
    public let rest: HandsRest
    /// Tell it when other tools than these have done something for them, as "scroll down" in the middle of a task. For the task it is as if they had done it
    /// with their own hands.
    public let didForThem: @Sendable (Person.Deed) -> Void
    /// Tell it when a click of theirs has gone to a window of Wisp's own, as to close a board: that is no use of the window that a task works in.
    public let clickedWisp: @Sendable () -> Void
    /// Call it before something that the person has just named is brought to the front in another way. Otherwise an app that a task has opened behind a
    /// moment ago is sent back there.
    public let letsStay: @Sendable () -> Void
    /// Call it when they stop everything. An app that they have asked for before, and that is still starting, stays behind then.
    public let dropsStarting: @Sendable () -> Void
    /// Opens a page that they have named, while they go on talking. A step that opens the same one a moment later finds it.
    public let opensEarly: @Sendable (URL) async throws -> Void
    /// What `HandsLoop.getReady` does. Must not block.
    public let prepare: @Sendable () -> Void
    /// What carries out a program of Claude's by itself.
    public private(set) var reflexes: any ReflexRunning = NoReflexes()
    /// Opens a web page behind their window, before Claude asks for it. The step that does finds it there. Returns at once. Never into the window that they are
    /// looking at.
    public var opensAhead: @Sendable (String) -> Void = { _ in }

    public init(
        listing: any ElementListing, hands: any HandsActing, settling: any ScreenSettling, watcher: any StopWatching,
        poster: any EventPosting, person: Person = .away, rest: HandsRest = HandsRest(),
        didForThem: @escaping @Sendable (Person.Deed) -> Void = { _ in }, clickedWisp: @escaping @Sendable () -> Void = {},
        letsStay: @escaping @Sendable () -> Void = {}, dropsStarting: @escaping @Sendable () -> Void = {},
        opensEarly: @escaping @Sendable (URL) async throws -> Void = { _ in throw HandsFailure.noSuchApp }, prepare: @escaping @Sendable () -> Void = {}
    ) {
        (self.rest, self.didForThem) = (rest, didForThem)
        (self.clickedWisp, self.letsStay, self.dropsStarting, self.opensEarly) = (clickedWisp, letsStay, dropsStarting, opensEarly)
        self.listing = listing
        self.hands = hands
        self.settling = settling
        self.watcher = watcher
        self.poster = poster
        self.person = person
        self.prepare = prepare
    }

    /// The same with something around some of its parts. Everything else goes along, so that nobody can forget it.
    public func with(
        listing: (any ElementListing)? = nil, hands: (any HandsActing)? = nil, settling: (any ScreenSettling)? = nil, rest: HandsRest? = nil,
        reflexes: (any ReflexRunning)? = nil
    ) -> HandsTools {
        var next = HandsTools(
            listing: listing ?? self.listing, hands: hands ?? self.hands, settling: settling ?? self.settling, watcher: watcher, poster: poster,
            person: person, rest: rest ?? self.rest, didForThem: didForThem, clickedWisp: clickedWisp, letsStay: letsStay, dropsStarting: dropsStarting, opensEarly: opensEarly,
            prepare: prepare
        )
        (next.reflexes, next.opensAhead) = (reflexes ?? self.reflexes, opensAhead)
        return next
    }
}

/// Everything a task works with.
struct HandsParts {
    let brain: any HandsBrain
    let pictures: any PictureTaking
    let listing: any ElementListing
    let hands: any HandsActing
    let settling: any ScreenSettling
    let watcher: any StopWatching
    let stage: any HandsStage
    let poster: any EventPosting
    let person: Person
    var rest = HandsRest()
    var reflexes: any ReflexRunning = NoReflexes()
}
