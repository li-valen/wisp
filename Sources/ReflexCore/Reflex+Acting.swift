import LiveWatchCore
import WispHandsCore

extension Reflex {
    /// Clicks all of them, one right after the other. The places are known by now, so nothing is looked at in between.
    /// - Parameters:
    ///   - text: What stands on it, if it was found by that.
    ///   - areNumbers: They were just read, and are nothing else. A burst of them is not held up.
    func click(_ list: [PixelRect], called text: String? = nil, areNumbers: Bool = false) throws {
        try check()
        // The same place once more only counts when the page has seen the first click. And nobody clicks here and there for long without a look.
        if let first = list.first, list.count == 1, before != nil {
            unseen += 1
            if clicked.wasLast(first) || unseen > 3 { _ = try fresh() }
        }
        var rest = list[...]
        let isRound = isRepeating
        if isRound, let first = rest.popFirst() {
            isRepeating = false
            try clickWhenReady(first)
        }
        parts.hands.getReady(for: Array(rest))
        before = newest
        let picture = newest, start = now, gap = pace.seconds
        for (index, box) in rest.enumerated() {
            if index > 0 { if let gap { parts.clock.sleep(until: start + Double(index) * gap) } else { try waitsForPage() } }
            if isRound, try hasBoardGone() { return }
            if !areNumbers, text == nil || newest.serial != readIn { try readsWhatIsThere(box) }
            try press(box, in: picture, called: text)
        }
        if isRound { try clicksWhatWasLost(of: list) }
    }

    /// Some pages mark what they have taken until the round is through. If some of a round is marked there and some is not, that was lost, and goes out once more,
    /// each when the one before can be seen. Others only flash for a moment, and there nothing is known.
    private func clicksWhatWasLost(of round: [PixelRect]) throws {
        let answer = 0.35, tries = 4
        guard let calm, marksWhatItTakes else { return }
        for _ in 0..<tries {
            var picture = newest, marked: Set<PixelRect> = []
            while true {
                let now = Set(round.filter { !picture.shows(calm, in: $0) })
                marksWhatItTakes = marked.isSubset(of: now)
                marked.formUnion(now)
                guard marksWhatItTakes, marked.count < Set(round).count, try !hasBoardGone() else { return }
                guard let next = try next(after: picture, until: lastAct + answer) else { break }
                picture = next
            }
            guard !marked.isEmpty else { return }
            for box in round where !marked.contains(box) {
                try press(box, in: picture)
                try waitsForPage()
            }
        }
    }

    /// Until the last click can be seen. A page that has shown nothing of two in a row does not get much time for the next.
    private func waitsForPage() throws {
        let longest = notShown < 2 ? 0.25 : 0.06, sent = lastAct, old = newest
        var picture = old
        while let next = try next(after: picture, until: sent + longest) {
            picture = next
            if next.at > sent - Self.play / 2, LookFinder.hasChanged(next, old, in: area) { return notShown = 0 }
        }
        notShown += 1
    }

    private func press(_ box: PixelRect, in picture: ColorPicture, called text: String? = nil) throws {
        try check()
        if let text { try parts.hands.mayPress(text) }
        try parts.hands.click(box.midX, box.midY)
        acted()
        clicked.clicked(box, in: picture, at: lastAct)
    }

    /// The same for a while: between two pictures of an animation there may be none of its squares.
    private func hasBoardGone() throws -> Bool {
        let limit = now + 0.1
        var picture = newest
        while isBoardGone(in: picture) {
            guard now < limit else { return true }
            if let next = try next(after: picture, until: limit) { picture = next }
        }
        return false
    }

    /// After a round of lights a page takes a moment until it takes clicks, and drops those that come before. Then nothing changes at all, so the first one goes
    /// out again. If none of them is answered, that was no light, and nothing else of the round is clicked either.
    private func clickWhenReady(_ box: PixelRect) throws {
        let (tries, answer) = (12, ready.answer)
        parts.clock.sleep(until: lightsOut + ready.next)
        for _ in 0..<tries {
            let old = newest
            before = old
            try press(box, in: old)
            let sent = lastAct
            var picture = old
            while let next = try next(after: picture, until: sent + answer) {
                picture = next
                guard next.at > sent - Self.play, let calm, LookFinder.changes(next, calm, in: area).contains(where: isAnswer) else { continue }
                return ready.hasWorked(at: sent - lightsOut, after: now - sent)
            }
            ready.wasDropped(at: sent - lightsOut)
        }
        throw Over(end: .quiet)
    }

    /// Whatever has changed by itself before is none.
    private func isAnswer(_ part: PicturePart) -> Bool { part.count >= 12 && !lights.others.contains { $0.containsMiddle(of: part.box) } }

    func key(_ chord: KeyChord) throws { try act { try parts.hands.press(chord) } }

    /// Letter by letter, with a line break as Return.
    func type(_ text: String) throws {
        try act {
            for letter in text {
                try check()
                if letter.isNewline { try parts.hands.press(KeyChord(.named(.enter))) } else { try parts.hands.type(String(letter)) }
            }
        }
    }

    func pause(_ seconds: Double) throws {
        let last = now + min(max(seconds, 0), 10), slice = 0.01
        while now < last {
            try check()
            parts.clock.sleep(until: min(last, now + slice))
        }
    }

    // MARK: - Whole moves

    /// The pixel that a program names belongs to no thing.
    struct NothingThere: Error {}

    /// Clicks each thing of that look as it comes. Ends like all of these: when nothing comes any more.
    /// - Parameter place: Where Claude has pointed for that look.
    func each(_ look: Look, at place: (x: Int, y: Int)? = nil, in area: PixelRect) throws {
        let look = try self.look(look, at: place)
        // Claude has pointed at the ground, and would only be told that nothing came of it.
        if let size = look.size, size.width * size.height * 3 > area.area { throw NothingThere() }
        (goesOnByItself, readsOn, expectsMore) = (true, true, true)
        defer { expectsMore = false }
        if try all(look, in: area).isEmpty { try go(in: area) }
        while true { try click([try see(look, in: area)]) }
    }

    private static let settles = 0.12
    /// So long a page may take to draw all of what a burst has done. What is left after that was not clicked.
    private static let draws = 0.25

    /// Clicks numbers in order, all of them at once, round after round.
    func order(in area: PixelRect) throws {
        // A board that was misread stands still, so no new picture would come to read it again.
        (goesOnByItself, readsOn, looksOn) = (true, true, true)
        defer { looksOn = false }
        var done: [SeenWords] = []
        while true {
            var doubted: [String] = []
            let board: [SeenWords] = try wait { picture in
                let picture = try settled(picture)
                let known = try goesOn(in: picture)
                if known != .none { return known == .pressed ? [] : nil }
                let isEarly = now - lastAct < Self.settles, board = NumberBoard.find(in: words.numbers(picture, in: area, isLate: isPageAhead))
                // What was just clicked is no board, in a picture from before the page has drawn all that came of it.
                let left = NumberBoard.left(of: done, in: board.numbers)
                if !left.isEmpty {
                    guard now - lastAct >= Self.draws else { return nil }
                    if left.count < done.count { return left }
                }
                // "NUMBERS 5, STRIKES 0 of 3" is no board, and there is something to press below it.
                if board.isRow { return counted(board.numbers) }
                // Half of the clicks may show by now, and reading that picture takes longer than the rest needs to come. The button is known from the last round.
                if isEarly, !onward.isEmpty, !isPageAhead { return nil }
                let found = try readOnward(in: picture, area)
                // The score of a game that is over is no board.
                if found != .none || offersRestart { return found == .pressed ? [] : nil }
                // Something else is counted here, or one was misread. That shows when it reads the same once more.
                let texts = board.numbers.map(\.text)
                guard texts.count > 2, texts == doubted else {
                    doubted = texts
                    // The page can still say what stood there a moment ago. Both have to say the same.
                    words.doubts(.numbers)
                    return nil
                }
                return counted(board.numbers)
            }
            if !board.isEmpty { (done, _) = (board, try click(board.map(\.box), areNumbers: true)) }
        }
    }

    /// Clicks what lights up, in the same order, round after round.
    func repeatLights(in area: PixelRect) throws {
        try go(in: area)
        while true { try click(try lights(in: area)) }
    }

    /// Clicks the moment something comes: that look, or without one any large change.
    func signal(_ look: Look?, in area: PixelRect) throws {
        let middle = PixelRect.around(area.midX, area.midY)
        // Claude may have written the first click before this. Another one would be too early.
        let hasBegun = actions > 0
        var hasButton = try !hasBegun && go(in: area)
        if !hasBegun, !hasButton { try click([middle]) }
        readsOn = false
        var waiting: ColorPicture?
        while true {
            let picture = try still(try fresh())
            waiting = waiting ?? picture
            try click([try signal(look, after: picture, in: area)])
            // Some go on by themselves, and there a click now would be too early.
            let next = try still(try fresh(), 0.1)
            guard let waiting, !next.shows(waiting, in: area, step: 4) else { continue }
            // "Once more" would begin all of it anew.
            if hasButton { try go(in: area) } else if try readOnward(in: next) == .pressed { hasButton = true } else { try beginsAgain(at: middle) }
            readsOn = false
        }
    }

    private func beginsAgain(at middle: PixelRect) throws { if offersRestart { throw Over(end: .quiet) } else { try click([middle]) } }

    /// What was there before, as a green sign beside it, is no signal.
    private func signal(_ look: Look?, after old: ColorPicture, in area: PixelRect) throws -> PixelRect {
        let there = look.map { LookFinder.things(old, $0, in: area) } ?? []
        return try wait(patience: (5, 2.5)) { picture in
            guard let look else {
                return LookFinder.changes(picture, old, in: area, by: 45).map(\.box).filter { $0.area * 50 > area.area }.max { $0.area < $1.area }
            }
            return LookFinder.things(picture, look, in: area).first { thing in
                !there.contains { $0.containsMiddle(of: thing) && $0.area * 2 > thing.area } && !clicked.isStale(thing, in: picture, at: now)
            }
        }
    }
}
