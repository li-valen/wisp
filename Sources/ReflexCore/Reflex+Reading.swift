import LiveWatchCore

// What is written there: words, numbers, and the buttons that lead on.
extension Reflex {
    // MARK: - Texts

    /// Waits for a line that fits. Its look is remembered: the next time the same pixels at the same place are enough, and nothing has to be read.
    func text(_ key: String, in area: PixelRect, _ fits: (String) -> Bool) throws -> SeenWords {
        var read: ColorPicture?
        return try wait { picture in
            if let found = knownText(key, in: picture) { return found }
            let picture = words.isExact(.lines) || isPageAhead ? picture : try still(picture)
            if let found = knownText(key, in: picture) { return found }
            if !isPageAhead, let read, !LookFinder.changes(read, picture, in: area).contains(where: { $0.count >= 12 }) { return nil }
            (read, readIn) = (picture, picture.serial)
            let all = words.lines(picture, in: area, isLate: isPageAhead).filter { fits($0.text) && !isStale($0.box, in: picture) }
            // A heading can have the same words as the button below it.
            guard let found = all.first(where: \.isButton) ?? all.min(by: { $0.text.count < $1.text.count }) else { return nil }
            if !isPageAhead { known[key] = picture.patch(found.box) }
            return found
        }
    }

    private func knownText(_ key: String, in picture: ColorPicture) -> SeenWords? {
        guard !isPageAhead, let look = known[key], picture.shows(look), !isStale(look.box, in: picture) else { return nil }
        return SeenWords(key, look.box, isButton: true)
    }

    /// Whether the same button was clicked a moment ago and the page has not seen it yet. Nothing is, once the page says itself that it has moved on. As long as no
    /// picture has come since, something else may be in its place by now.
    private func isStale(_ box: PixelRect, in picture: ColorPicture) -> Bool {
        if isPageAhead { return false }
        if picture.serial <= actedOn, now - lastAct < Self.unanswered, clicked.wasLast(box) { return true }
        return clicked.isStale(box, in: picture, at: now, isText: true)
    }

    /// All lines that are there now, from top to bottom.
    func texts(in area: PixelRect) throws -> [SeenWords] {
        let picture = try still(try fresh())
        return words.lines(picture, in: area)
    }

    /// Waits until something is written there that came after the last click or key. A change in the area itself is what it wants, but some pages show the same
    /// word twice in a row, so after a moment one anywhere will do.
    func read(in area: PixelRect) throws -> String {
        let mustBeNew = actions > 0 && hasRead, old = before, moment = lastAct
        hasRead = true
        return try wait { first in
            var picture = first
            if mustBeNew, let old {
                let isNew = { (picture: ColorPicture) in picture.serial > old.serial && LookFinder.hasChanged(picture, old, in: area) }
                while !isPageAhead, !isNew(picture), let next = try next(after: picture, until: moment + 0.15) { picture = next }
                if !isPageAhead, !isNew(picture), !LookFinder.hasChanged(picture, old, in: self.area) { return nil }
            }
            let line = Self.line(of: words.lines(try settled(picture), in: area, isLate: isPageAhead))
            return line.isEmpty ? nil : line
        }
    }

    /// In the order in which somebody would read it: pages name their parts in another one now and then.
    static func line(of all: [SeenWords]) -> String {
        all.sorted { one, other in abs(one.box.midY - other.box.midY) > min(one.box.height, other.box.height) / 2 ? one.box.midY < other.box.midY : one.box.x < other.box.x }
            .map(\.text).joined(separator: " ")
    }

    // MARK: - Numbers

    /// Waits for whole numbers, the smallest first.
    func numbers(in area: PixelRect) throws -> [SeenWords] {
        try wait { picture in
            let all = words.numbers(try settled(picture), in: area, isLate: isPageAhead)
            let board = NumberBoard.find(in: all)
            return all.isEmpty ? nil : counted(board.isRow ? board.numbers : all)
        }
    }

    /// As many as in the round before means that this one went wrong.
    func counted(_ all: [SeenWords]) -> [SeenWords] {
        pace.board(of: all.count, answer: lastAnswer)
        return all
    }

    /// Nothing new for most of a frame's time. A picture that is late anyway is not waited for.
    func settled(_ picture: ColorPicture) throws -> ColorPicture { isPageAhead ? picture : try still(picture, 0.012) }

    // MARK: - Leading on

    private static let leads: Set<String> = [
        "start", "begin", "next", "continue", "play", "go", "ok", "okay", "ready", "weiter", "los", "starten", "beginnen", "spielen", "suivant", "continuer", "commencer", "jouer",
        "siguiente", "continuar", "empezar", "comenzar", "jugar", "avanti", "inizia", "开始", "继续", "下一步", "スタート", "次へ", "시작", "계속",
    ]
    /// What may stand behind one of them. Wisp presses these by itself, without Claude, so anything else is not for it: "Start free trial", "Go premium",
    /// "Continue to checkout", "Continue as Maria".
    private static let inGames: Set<String> = [
        "game", "level", "round", "quiz", "test", "question", "challenge", "training", "practice", "puzzle", "turn", "stage", "now", "here", "the", "to", "playing", "typing",
        "spiel", "runde", "frage", "jetzt", "geht", "s", "jeu", "partie", "niveau", "le", "la", "el", "juego", "nivel", "ronda", "pregunta",
    ]
    /// These would begin all of it anew.
    private static let restarts: Set<String> = ["again", "retry", "restart", "new", "over", "erneut", "nochmal", "neu", "recommencer", "encore", "nuevo", "vez"]

    static func beginsAnew(_ text: String) -> Bool {
        let words = text.lowercased().split { !$0.isLetter }.map(String.init)
        return words.count <= 3 && (words.contains(where: restarts.contains) || words == ["once", "more"]) && words != ["new"]
    }

    static func isOfAGame(_ word: String) -> Bool { restarts.contains(word) || leads.contains(word) || inGames.contains(word) }

    static func leadsOn(_ text: String) -> Bool {
        let words = text.lowercased().split { !$0.isLetter }.map(String.init)
        guard words.count <= 3, let first = words.first, leads.contains(first) else { return false }
        return words.dropFirst().allSatisfy { leads.contains($0) || inGames.contains($0) }
    }

    private static let begins: Set<String> = ["start", "begin", "play", "starten", "beginnen", "spielen", "los", "commencer", "jouer", "empezar", "comenzar", "jugar", "inizia", "开始", "スタート", "시작"]
    private static let parts: Set<String> = ["level", "round", "stage", "turn", "question", "runde", "frage", "niveau", "nivel", "ronda", "pregunta", "next"]

    /// Once this game has begun, "Play now" somewhere else begins another one, and mostly it is an ad. Where a button has led on before, or for the next level, it
    /// belongs to this one.
    func leadsOnHere(_ line: SeenWords) -> Bool { Self.leadsOn(line.text) && !beginsAnother(line) }

    private func beginsAnother(_ line: SeenWords) -> Bool {
        let words = line.text.lowercased().split { !$0.isLetter }.map(String.init)
        guard !onward.isEmpty, let first = words.first, Self.begins.contains(first), !words.contains(where: Self.parts.contains) else { return false }
        return !onward.contains { $0.box.padded(by: $0.box.height * 2).containsMiddle(of: line.box) }
    }

    /// What came of looking for a button that leads on.
    enum Onward {
        case none, pressed
        /// It is there, and was pressed a moment ago.
        case waits
    }

    /// Clicks what leads on, if it is there. From then on whoever waits does that as well when it comes. Whether there was one.
    @discardableResult
    func go(in area: PixelRect) throws -> Bool {
        (goesOnByItself, readsOn) = (true, true)
        var picture = try fresh()
        if try goesOn(in: picture) == .pressed { return true }
        if !words.isExact(.lines), !isPageAhead { picture = try still(picture) }
        return try goesOn(in: picture) == .pressed || readOnward(in: picture, area) == .pressed
    }

    /// By the looks that are known already.
    func goesOn(in picture: ColorPicture) throws -> Onward {
        guard !isPageAhead else { return .none }
        let there = onward.filter { picture.shows($0) }
        guard let look = there.first(where: { !isStale($0.box, in: picture) }) else { return there.isEmpty ? .none : .waits }
        try click([look.box])
        pressedOnward = look
        return .pressed
    }

    /// Reads what is there to find one. Not twice in pictures that look the same.
    func readOnward(in picture: ColorPicture, _ place: PixelRect? = nil) throws -> Onward {
        let area = place ?? self.area, most = 6
        if !isPageAhead, let nothingThere, isSureOfNothing || now - lookedForNothing < 0.5, !LookFinder.changes(nothingThere, picture, in: area).contains(where: { $0.count >= 12 }) { return .none }
        let lines = words.lines(picture, in: area, isLate: isPageAhead)
        readIn = picture.serial
        offersRestart = actions > 1 && lines.contains { Self.beginsAnew($0.text) }
        isLastGameOver = !hasDoneSomething && !hasBegunAnew && lines.contains { Self.beginsAnother($0.text) }
        let there = lines.filter(leadsOnHere)
        // The page names it before it can be seen, as long as it comes in slowly, and what it looks like then is only the ground.
        let all = there.filter { !isStale($0.box, in: picture) && (isPageAhead || WordBoxes.canBeSeen(picture, in: $0.box)) }
        guard let found = all.first(where: \.isButton) ?? all.last else {
            if there.isEmpty, !isPageAhead {
                // A busy page may still have said what stood there before, so the same picture is read once more a little later.
                isSureOfNothing = nothingThere.map { !LookFinder.hasChanged($0, picture, in: area) } ?? false
                (nothingThere, lookedForNothing) = (picture, now)
            }
            return there.isEmpty ? .none : .waits
        }
        (offersRestart, isLastGameOver) = (false, false)
        if !isPageAhead { onward = onward.suffix(most - 1) + [picture.patch(found.box)] }
        let look = picture.patch(found.box)
        try click([found.box], called: found.text)
        if !isPageAhead { pressedOnward = look }
        return .pressed
    }
}
