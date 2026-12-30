import LiveWatchCore
import WispHandsCore

/// The functions of a program. All of them block the thread of the script, and each looks after itself: whoever looks waits for what the last click has changed,
/// so the simplest loop is right. One for each program.
final class Reflex {
    /// How often a stop is looked for while nothing comes.
    private static let slice = 0.008
    /// How long the last click may take to show.
    private static let reaction = 0.3
    /// A button that leads on always does something, and a page may load that first. Mostly the button goes and something else comes. If only one of the two happens,
    /// it may be the pointer on the button, or an ad beside it, and the rest takes a little longer.
    private static let leading = (most: 3.0, alone: 1.0)
    /// When no picture comes for so long, the page itself is asked whether it has moved on.
    private static let glance = 0.04
    /// So long after a click what stood there counts as clicked, if no picture has come since.
    static let unanswered = 1.0
    /// So long something may still come on a page that offers to begin anew, before the first click.
    private static let lastGame = 1.5
    /// How far the time of a picture may be off: one frame.
    static let play = 0.02
    /// Asking whether it may go on takes less than this, unless it has waited.
    private static let shortest = 0.05

    let parts: ReflexParts
    /// Where it looks and clicks, in pixels of Claude's picture.
    let area: PixelRect
    /// The picture that Claude had, or the first one if that is gone.
    let given: ColorPicture
    let words: WordEyes
    /// What was written in the picture that Claude had.
    let givenWords: [SeenWords]
    let clicked = ClickMemory()
    let begin: Double, seconds: Double
    /// How long it has waited while the person talked to Wisp. That costs a program nothing.
    private(set) var rested = 0.0
    var end: Double { begin + seconds + rested }

    // What it remembers from one call to the next.
    var pace = ReflexPace()
    /// The picture right before the last click or key, until something has looked at what came of it.
    var before: ColorPicture?
    var lastAct = -Double.infinity
    /// The number of the newest picture then.
    private(set) var actedOn = -1
    var actions = 0
    /// The longest time that anybody had to wait for something.
    var longest = 0.0
    /// How long it took until what the last click has done could be seen. Endless if it was nothing.
    private(set) var lastAnswer = 0.0
    /// How often in a row a click has changed nothing.
    private var idleActions = 0
    /// How many single clicks went out since anybody has looked.
    var unseen = 0
    /// How many in a row the page has shown nothing of, although somebody waited for it.
    var notShown = 0
    /// The page has moved on and the picture has not come yet. Until it does, only what the page says about itself counts.
    private(set) var isPageAhead = false
    /// What the last look of `wait` was at.
    var seen: ColorPicture?
    /// Where a text was found, and how it looked there.
    var known: [String: ColorPicture.Patch] = [:]
    /// Words that were read before a click on them, and that may be clicked.
    var harmless: [ColorPicture.Patch] = []
    /// The number of the picture in which a text was found last.
    var readIn = -1
    /// The buttons that lead on, how they looked, and whether whoever waits presses them as well.
    var onward: [ColorPicture.Patch] = [], goesOnByItself = false
    /// The one that was pressed last, as long as nobody has looked what came of it.
    var pressedOnward: ColorPicture.Patch?
    /// Whether whoever waits also reads what is there, to find a button of that kind that it has not seen yet. That takes a moment in which nothing is seen.
    var readsOn = false
    /// Whether it looks again and again at a picture that stands still.
    var looksOn = false
    /// Whether more has to come soon after the first click, as in a game. Otherwise the first one may have been all of it for a long while.
    var expectsMore = false
    /// The last picture that had nothing to go on with.
    var nothingThere: ColorPicture?, lookedForNothing = 0.0, isSureOfNothing = false
    var hasRead = false
    var lights = LightWatch.Known(), calm: ColorPicture?, lightsOut = 0.0, ready = ReadyTime(), isRepeating = false
    /// Whether the places that were clicked stay marked until the round is through, as far as anybody knows.
    var marksWhatItTakes = true
    /// "Once more" stands there and nothing to go on with, so the game is over unless something comes soon.
    var offersRestart = false
    /// The same before the program has done anything: then that was the last game, and whoever asks for one wants another.
    var isLastGameOver = false, hasBegunAnew = false
    /// Whether the page has answered a click or key, whatever it was.
    private(set) var hasDoneSomething = false
    /// What a solver has found or where it got stuck, for Claude.
    var finding: String?

    init?(_ parts: ReflexParts, area: PixelRect, given: ColorPicture?, words givenWords: [SeenWords] = [], seconds: Double) {
        guard let first = given ?? parts.eyes.newest else { return nil }
        (self.parts, self.area, self.given, self.givenWords) = (parts, area, first, givenWords)
        words = WordEyes(parts.reader, parts.others, parts.clock)
        (begin, self.seconds) = (parts.clock.now(), seconds)
        parts.eyes.onPicture { [clicked] in clicked.saw($0) }
        seen = given
    }

    var now: Double { parts.clock.now() }

    /// The newest picture. There is one before a program begins.
    var newest: ColorPicture { parts.eyes.newest ?? given }

    /// Whether it must not go on, for whoever only asks. Nobody waits here.
    var hasToEnd: Bool { now >= end || parts.isStopped() }

    /// Throws once it must not go on, and waits while the person talks to Wisp.
    func check() throws {
        let asked = now
        try parts.isAllowed()
        if now - asked > Self.shortest { rested += now - asked }
        guard now < end else { throw Over(end: .timeIsUp) }
    }

    /// The first picture after that one, or nil if none came by then.
    func next(after picture: ColorPicture, until limit: Double = .infinity) throws -> ColorPicture? {
        while true {
            try check()
            let now = now, last = min(limit, end)
            if let next = parts.eyes.next(after: picture.serial, until: min(last, now + Self.slice)) { return next }
            if self.now >= last { return nil }
        }
    }

    // MARK: - After a click

    /// The picture that shows what the last click or key has done, or the newest one if nothing changes.
    func fresh() throws -> ColorPicture {
        try check()
        var picture = newest
        guard let old = before else { return picture }
        (before, unseen, isPageAhead) = (nil, 0, false)
        if let button = pressedOnward {
            pressedOnward = nil
            return try led(on: button, from: old)
        }
        let limit = lastAct + Self.reaction
        while true {
            let hasChanged = picture.serial > old.serial && LookFinder.hasChanged(picture, old, in: area)
            if hasChanged, picture.at > lastAct { break }
            // It came after the click and says that it is older: it was on its way, or its time is that of the beginning of the frame, and what the click has done
            // is in it already. If no later one comes, that is it.
            let step = hasChanged ? Self.play : words.knowsThePage ? Self.glance : Self.reaction
            if let next = try next(after: picture, until: min(limit, now + step)) { picture = next; continue }
            if hasChanged { break }
            isPageAhead = words.hasMovedOn()
            if isPageAhead { break }
            if now < limit { continue }
            try hadNoEffect()
            return newest
        }
        (idleActions, lastAnswer, hasDoneSomething) = (0, now - lastAct, true)
        return picture
    }

    /// The picture that shows where a button has led to. What was there before must not be taken for that.
    private func led(on button: ColorPicture.Patch, from old: ColorPicture, asksPage: Bool = true) throws -> ColorPicture {
        var picture = newest
        let around = button.box.padded(by: max(8, button.box.height * 3 / 2))
        while true {
            let changes = picture.serial > old.serial ? LookFinder.changes(picture, old, in: area).filter { $0.count >= 3 } : []
            let isGone = !picture.shows(button), isElsewhere = changes.contains { !around.containsMiddle(of: $0.box) }
            if isGone && isElsewhere || !changes.isEmpty && now >= lastAct + Self.leading.alone { break }
            guard now < lastAct + Self.leading.most else {
                try hadNoEffect()
                return newest
            }
            if let next = try next(after: picture, until: now + Self.glance) { picture = next; continue }
            isPageAhead = asksPage && words.hasMovedOn()
            if isPageAhead { break }
        }
        (idleActions, hasDoneSomething) = (0, true)
        return picture
    }

    /// The same for whoever goes by the picture alone: the page may have said that it has moved on before that can be seen.
    func shown() throws -> ColorPicture {
        if let button = pressedOnward, let old = before {
            (before, unseen, isPageAhead, pressedOnward) = (nil, 0, false, nil)
            return try led(on: button, from: old, asksPage: false)
        }
        let old = try fresh()
        guard isPageAhead else { return old }
        isPageAhead = false
        var picture = old
        let limit = now + Self.leading.alone
        while let next = try next(after: picture, until: limit) {
            picture = next
            if LookFinder.hasChanged(picture, old, in: area) { break }
        }
        return picture
    }

    private func hadNoEffect() throws {
        (idleActions, lastAnswer) = (idleActions + 1, .infinity)
        words.hadNoEffect()
        if idleActions >= 3, actions > 3 { throw Over(end: .quiet) }
    }

    /// The same once nothing moves any more: no new picture for `hold`.
    func still(_ picture: ColorPicture, _ hold: Double = 0.02) throws -> ColorPicture {
        var picture = picture
        let limit = now + 0.25
        while now < limit, let next = try next(after: picture, until: now + hold) {
            let isSame = !LookFinder.hasChanged(next, picture, in: area)
            picture = next
            if isSame { break }
        }
        return picture
    }

    // MARK: - Waiting

    /// Looks at one picture after the other until there is something. It is over when nothing comes any more: after some clicks and four times the longest wait
    /// so far. Something rare may take as long as it takes.
    func wait<Found>(patience: (least: Double, times: Double) = (2, 4), _ look: (ColorPicture) throws -> Found?) throws -> Found {
        let asked = now, before = rested
        /// Moves on with every moment in which the person has talked.
        var begun: Double { asked + rested - before }
        var picture = try fresh()
        while true {
            let start = begun
            if goesOnByItself, try goesOn(in: picture) == .pressed { picture = try fresh() }
            if let found = try look(picture) {
                if !isPageAhead { seen = picture }
                (longest, offersRestart, isLastGameOver) = (max(longest, now - start), false, false)
                return found
            }
            let idle = isLastGameOver ? Self.lastGame : offersRestart ? max(0.5, longest * 1.5) : actions > (expectsMore ? 0 : 1) && longest < 10 ? min(max(patience.least, longest * patience.times), 30) : .infinity
            // Something beside the game may move for ever, and then there is always another picture.
            if offersRestart || isLastGameOver, now >= start + idle { throw Over(end: .quiet) }
            if let next = try next(after: picture, until: min(start + idle, looksAgain(at: now, since: start))) {
                (picture, isPageAhead) = (next, false)
            } else if now >= begun + idle {
                throw Over(end: .quiet)
            } else if readsOn, now - start > 0.25, try readOnward(in: picture) == .pressed {
                picture = try fresh()
            }
        }
    }

    /// What was clicked counts again after a moment, also in the very same picture.
    private func looksAgain(at now: Double, since start: Double) -> Double {
        if now < lastAct + ClickMemory.echo { return lastAct + ClickMemory.echo + 0.001 }
        return now < lastAct + Self.unanswered + 0.1 || looksOn || readsOn && now < start + 1.2 ? now + 0.1 : .infinity
    }

    // MARK: - Acting

    func act(_ deed: () throws -> Void) throws {
        try check()
        before = newest
        try deed()
        acted()
    }

    func acted() {
        (lastAct, actedOn) = (now, newest.serial)
        actions += 1
    }
}

/// Everything around a program.
struct ReflexParts {
    let clock: any ReflexClock
    let eyes: any ReflexEyes
    let reader: any PictureReading
    let others: any SecondEyes
    let hands: any ReflexActing
    /// Throws `Over` after a stop, and waits while the hands rest.
    let isAllowed: () throws -> Void
    /// The same as a question, which does not wait.
    var isStopped: () -> Bool = { false }
}
