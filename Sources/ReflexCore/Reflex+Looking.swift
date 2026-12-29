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
        var picture = try fresh()
        let hold = now + settling
        while now < hold, let next = try next(after: picture, until: hold) { picture = next }
        // Places that were ever lit may be so again by now.
        let calm = self.calm.map { picture.showing($0, at: lights.places) } ?? picture
        var watch = LightWatch(lights, calm: calm, area: area, clicked: clicked.boxes(since: now - 1), lastClick: lastAct)
        var isGone = false
        while !watch.isOver(picture, at: now) {
            let last = start + max(3, longest * 2), limit = watch.found.isEmpty && !watch.hasEcho ? last : now + 0.02
            if goesOnByItself, watch.found.isEmpty, try goesOn(in: picture) == .pressed { picture = try fresh() }
            if let next = try next(after: picture, until: isGone ? now + 0.1 : limit) { picture = next } else if watch.found.isEmpty, now >= last { throw Over(end: .quiet) }
            // The board itself has made way for something else: "Once more" ends it, "Next level" goes on.
            isGone = lights.places.count > 1 && lights.places.allSatisfy { !picture.shows(calm, in: $0) }
            if isGone, now - start > 0.4 {
                if try readOnward(in: picture) == .pressed { picture = try fresh() } else if offersRestart { throw Over(end: .quiet) }
            }
        }
        longest = max(longest, now - start)
        (lights, self.calm, lightsOut, isRepeating) = (watch.learned, picture, watch.lastOut, true)
        seen = picture
        return watch.found
    }
}
