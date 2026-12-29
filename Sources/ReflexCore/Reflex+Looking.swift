import LiveWatchCore

// Things by their look, whatever has changed, and what lights up.
extension Reflex {
    /// A sample of the picture that Claude had, and never of what is there now: the pixel is one of that picture.
    func look(at x: Int, _ y: Int) -> Look? { LookFinder.sample(given, x, y, in: area) }

    /// Waits for the largest thing that looks like this.
    func see(_ look: Look, in area: PixelRect) throws -> PixelRect {
        let start = now
        return try wait { picture in
            if let found = things(look, in: picture, area) { return found }
            // A color that Claude has only guessed may be another shade of it.
            guard look.isGuess, now - start > 0.3 else { return nil }
            return things(Look(name: look.name), in: picture, area)
        }
    }

    private func things(_ look: Look, in picture: ColorPicture, _ area: PixelRect) -> PixelRect? {
        LookFinder.things(picture, look, in: area).first { !clicked.isStale($0, in: picture, at: now) }
    }

    func all(_ look: Look, in area: PixelRect) throws -> [PixelRect] { LookFinder.things(try fresh(), look, in: area) }

    /// Waits until something looks different from when the program last looked, at first from the picture that Claude had. The place of it.
    func change(in area: PixelRect) throws -> PixelRect {
        let old = seen ?? given
        return try wait { picture in
            // The picture that Claude had is a JPEG, so this has to be more than its noise.
            guard LookFinder.changes(picture, old, in: area, by: 45).contains(where: { $0.count >= 12 }) else { return nil }
            let picture = try still(picture)
            return LookFinder.largestChange(picture, old, in: area).map { LookFinder.button(picture, old, in: $0) ?? $0 }
        }
    }

    // MARK: - Lights

    /// What lights up, in the order in which it did, once all of it is out again.
    func lights(in area: PixelRect) throws -> [PixelRect] {
        let start = now, settling = 0.04
        var picture = try shown()
        if self.calm == nil {
            picture = try standingStill(picture)
        } else {
            let hold = now + settling
            while now < hold, let next = try next(after: picture, until: hold) { picture = next }
        }
        // Places that were ever lit may be so again by now.
        let calm = self.calm.map { picture.showing($0, at: lights.places) } ?? picture
        var watch = LightWatch(lights, calm: calm, area: area, clicked: clicked.boxes(since: now - 1), lastClick: lastAct)
        while !watch.isOver(picture, at: now) {
            let last = start + max(3, longest * 2)
            if watch.isIdle {
                if now >= last { throw Over(end: .quiet) }
                if goesOnByItself, try goesOn(in: picture) == .pressed { return [] }
                // The board has made way for something else: "Once more" ends it, "Next level" goes on.
                if watch.hasMoved, now - start > 0.4, isBoardGone(in: picture) {
                    if try readOnward(in: picture) == .pressed { return [] } else if offersRestart { throw Over(end: .quiet) }
                }
            }
            if let next = try next(after: picture, until: watch.isUnsettled ? now + 0.02 : min(last, now + 0.1)) { picture = next }
        }
        longest = max(longest, now - start)
        (lights, self.calm, lightsOut, isRepeating) = (watch.learned, picture, watch.lastOut, true)
        seen = picture
        return watch.found
    }

    /// Before the first round nobody knows how the board looks when nothing is lit, and it may come in turning or fading. Not for long: an ad may never stand still.
    private func standingStill(_ first: ColorPicture) throws -> ColorPicture {
        let moment = 0.06, longest = 0.6
        var old = first
        let limit = now + longest
        while now < limit {
            var picture = old
            let until = now + moment
            while now < until, let next = try next(after: picture, until: until) { picture = next }
            guard LookFinder.hasChanged(picture, old, in: area) else { return picture }
            old = picture
        }
        return old
    }

    /// Whether there is another page by now. A board that lights up, turns its squares or hops is still there: most of its places have an edge around them. After the
    /// end of a game they have none, and that lasts.
    func isBoardGone(in picture: ColorPicture) -> Bool {
        guard let calm, !lights.places.isEmpty else { return false }
        let squares = lights.places.filter { LookFinder.hasEdge(calm, $0) }
        // What lights up on the bare ground has no edge when it is out. There the places have to look different, but for those that were just clicked.
        guard !squares.isEmpty else {
            let fresh = clicked.boxes(since: now - 0.5), others = lights.places.filter { place in !fresh.contains { place.containsMiddle(of: $0) } }
            return !others.isEmpty && others.allSatisfy { !picture.shows(calm, in: $0) }
        }
        return squares.filter { LookFinder.hasEdge(picture, $0) }.count * 2 < squares.count
    }
}
