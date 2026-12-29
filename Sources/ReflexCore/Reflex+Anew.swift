import LiveWatchCore

// The last game is over, and somebody asks for it again: then its page is there with a score, and "Try again" has to be pressed first.
extension Reflex {
    /// Beside the words that begin a game or a part of it. Together they are pressed without Claude, so anything else is not for it: "Order again", "New account".
    private static let withThem: Set<String> = ["try", "versuchen", "spielen", "once", "more", "volver", "a", "de", "otra", "une", "fois"]
    private static let alone: Set<String> = ["replay", "rejouer", "reessayer", "rigioca", "重新开始", "再来一次", "もう一度"]

    static func beginsAnother(_ text: String) -> Bool {
        let words = text.lowercased().split { !$0.isLetter }.map(String.init)
        if words.count == 1, let word = words.first, alone.contains(word) { return true }
        return beginsAnew(text) && words != ["over"] && words.allSatisfy { withThem.contains($0) || isOfAGame($0) }
    }

    /// Presses it, once for each program, and never after something else has worked: then the game that is over is the one that was asked for.
    @discardableResult
    func beginsAnew() throws -> Bool {
        guard !hasDoneSomething, !hasBegunAnew else { return false }
        let picture = try still(try fresh()), lines = words.lines(picture, in: area), all = lines.filter { Self.beginsAnother($0.text) }
        guard !lines.contains(where: leadsOnHere), let button = all.first(where: \.isButton) ?? all.last else { return false }
        (hasBegunAnew, isLastGameOver) = (true, false)
        let look = picture.patch(button.box)
        try click([button.box], called: button.text)
        pressedOnward = look
        return true
    }

    /// A whole move. If there was nothing to do in it because the last game is over, once more in the next one.
    func playing(_ move: () throws -> Void) throws {
        do { try move() } catch let over as Over where over.end == .quiet && !hasDoneSomething {
            guard try beginsAnew() else { throw over }
            try move()
        }
    }

    /// Whether Claude has pointed at the words of a page that says how the last game went. It knows from that one where the first target will be.
    private func isWritten(at place: (x: Int, y: Int)) -> Bool {
        givenWords.contains { Self.beginsAnother($0.text) } && givenWords.contains { $0.box.padded(by: 6).contains(x: place.x, y: place.y) }
    }

    /// The look of what Claude has pointed at, or of what is in that place once the next game is there.
    func look(_ look: Look, at place: (x: Int, y: Int)?) throws -> Look {
        guard let place else { return look }
        if isWritten(at: place) { try beginsAnew() }
        guard hasBegunAnew else { return look }
        guard let next = LookFinder.sample(try still(try fresh()), place.x, place.y, in: area), next.size != nil else { throw NothingThere() }
        return next
    }
}
