import LiveWatchCore

// What is written there: words, numbers, and the buttons that lead on.
extension Reflex {
    // MARK: - Texts

    /// Waits for a line that fits. Its look is remembered: the next time the same pixels at the same place are enough, and nothing has to be read.
    func text(_ key: String, in area: PixelRect, _ fits: (String) -> Bool) throws -> SeenWords {
        var read: ColorPicture?
        return try wait { picture in
            if let found = knownText(key, in: picture) { return found }
            let picture = words.isExact(.lines) ? picture : try still(picture)
            if let found = knownText(key, in: picture) { return found }
            if let read, !LookFinder.changes(read, picture, in: area).contains(where: { $0.count >= 12 }) { return nil }
            read = picture
            let all = words.lines(picture, in: area).filter { fits($0.text) && !clicked.isStale($0.box, in: picture, at: now, isText: true) }
            // A heading can have the same words as the button below it.
            guard let found = all.first(where: \.isButton) ?? all.min(by: { $0.text.count < $1.text.count }) else { return nil }
            known[key] = picture.patch(found.box)
            return found
        }
    }

    private func knownText(_ key: String, in picture: ColorPicture) -> SeenWords? {
        guard let look = known[key], picture.shows(look), !clicked.isStale(look.box, in: picture, at: now, isText: true) else { return nil }
        return SeenWords(key, look.box, isButton: true)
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
                while !isNew(picture), let next = try next(after: picture, until: moment + 0.15) { picture = next }
                if !isNew(picture), !LookFinder.hasChanged(picture, old, in: self.area) { return nil }
            }
            let line = Self.line(of: words.lines(try still(picture, 0.012), in: area))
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
            let all = words.numbers(try still(picture, 0.012), in: area)
            return all.isEmpty ? nil : counted(all)
        }
    }

    /// As many as in the round before means that this one went wrong.
    func counted(_ all: [SeenWords]) -> [SeenWords] {
        pace.board(of: all.count)
        return all
    }

    // MARK: - Leading on

    private static let leads: Set<String> = [
        "start", "begin", "next", "continue", "play", "go", "ok", "okay", "ready", "weiter", "los", "starten", "beginnen", "spielen", "suivant", "continuer", "commencer", "jouer",
        "siguiente", "continuar", "empezar", "comenzar", "jugar", "avanti", "inizia", "开始", "继续", "下一步", "スタート", "次へ", "시작", "계속",
    ]
    /// These would begin all of it anew.
    private static let restarts: Set<String> = ["again", "retry", "restart", "new", "over", "erneut", "nochmal", "neu", "recommencer", "encore", "nuevo", "vez"]

    static func leadsOn(_ text: String) -> Bool {
        let words = text.lowercased().split { !$0.isLetter }.map(String.init)
        return words.count <= 3 && words.first.map(leads.contains) ?? false && !words.contains(where: restarts.contains)
    }

    /// Clicks what leads on, if it is there. From then on whoever waits does that as well when it comes. Whether there was one.
    @discardableResult
    func go(in area: PixelRect) throws -> Bool {
        (goesOnByItself, readsOn) = (true, true)
        var picture = try fresh()
        if try goesOn(in: picture) { return true }
        if !words.isExact(.lines) { picture = try still(picture) }
        return try goesOn(in: picture) || readOnward(in: picture, area)
    }

    func goesOn(in picture: ColorPicture) throws -> Bool {
        guard let look = onward.first(where: { picture.shows($0) && !clicked.isStale($0.box, in: picture, at: now, isText: true) }) else { return false }
        try click([look.box])
        return true
    }

    /// Reads what is there to find such a button. Not twice in pictures that look the same.
    func readOnward(in picture: ColorPicture, _ place: PixelRect? = nil) throws -> Bool {
        let area = place ?? self.area, most = 6
        if let nothingThere, !LookFinder.changes(nothingThere, picture, in: area).contains(where: { $0.count >= 12 }) { return false }
        let all = words.lines(picture, in: area).filter { Self.leadsOn($0.text) && !clicked.isStale($0.box, in: picture, at: now, isText: true) }
        guard let found = all.first(where: \.isButton) ?? all.last else {
            nothingThere = picture
            return false
        }
        onward = onward.suffix(most - 1) + [picture.patch(found.box)]
        try click([found.box], called: found.text)
        return true
    }
}
