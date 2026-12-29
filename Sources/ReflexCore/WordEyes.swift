import LiveWatchCore

/// Reads what is written in the area, each time in the way that is best just then: see `SourceChoice`.
final class WordEyes {
    enum Kind: Hashable { case numbers, lines }

    private let reader: any PictureReading, other: any SecondEyes, clock: any ReflexClock
    private(set) var choices: [Kind: SourceChoice] = [.numbers: SourceChoice(), .lines: SourceChoice()]
    /// What was read last, so that a click without effect is held against it.
    private var last: Kind?
    /// All that the other one has said last.
    private var said: [SeenWords] = []

    init(_ reader: any PictureReading, _ other: any SecondEyes, _ clock: any ReflexClock) { (self.reader, self.other, self.clock) = (reader, other, clock) }

    /// Whether the page itself says it, so that nobody has to wait until the picture stands still.
    func isExact(_ kind: Kind) -> Bool { choices[kind]?.current == .other }

    /// Something was clicked where the last reading said, and nothing has changed.
    func hadNoEffect() {
        guard let last, var choice = choices[last], choice.seconds.count > 1 else { return }
        choice.failed(choice.current)
        choices[last] = choice
    }

    /// What was read makes no sense. The next time the other one reads.
    func doubts(_ kind: Kind) {
        guard var choice = choices[kind] else { return }
        choice.failed(choice.current)
        choices[kind] = choice
    }

    /// - Parameter isLate: The page has moved on and the picture has not: `hasMovedOn` has said so.
    func numbers(_ picture: ColorPicture, in area: PixelRect, isLate: Bool = false) -> [SeenWords] {
        (isLate ? Self.fitting(said, .numbers, area) : read(.numbers, picture, in: area)).sorted { ($0.number ?? 0) < ($1.number ?? 0) }
    }

    func lines(_ picture: ColorPicture, in area: PixelRect, isLate: Bool = false) -> [SeenWords] {
        isLate ? Self.fitting(said, .lines, area) : read(.lines, picture, in: area)
    }

    /// Whether the other one was right before, and may be asked now.
    var knowsThePage: Bool { choices.values.contains { $0.current == .other } && choices.values.allSatisfy { $0.asksOther(at: clock.now()) } }

    /// Whether the page has other words by now than when it was read last. That can be known before there is a picture of it.
    func hasMovedOn() -> Bool {
        guard knowsThePage, let words = other.answer(to: other.ask(), until: clock.now() + 0.03)?.words, !words.isEmpty, words != said else { return false }
        said = words
        return true
    }

    private func read(_ kind: Kind, _ picture: ColorPicture, in area: PixelRect) -> [SeenWords] {
        var choice = choices[kind] ?? SourceChoice()
        defer { (choices[kind], last) = (choice, kind) }
        let begin = clock.now()
        guard choice.asksOther(at: begin) else { return fromPicture(kind, picture, area) }
        let ticket = other.ask()
        if choice.isDecided, choice.current == .other {
            if let words = alone(kind, ticket, picture, area, &choice, since: begin) { return words }
            return fromPicture(kind, picture, area)
        }
        let seen = fromPicture(kind, picture, area), took = clock.now() - begin
        // Only the first time somebody waits for the slower one.
        guard let sight = other.answer(to: ticket, until: choice.isDecided ? clock.now() : begin + choice.patience) else {
            choice.wasLate()
            return seen
        }
        self.said = sight.words ?? self.said
        guard let said = sight.words.map({ Self.fitting($0, kind, area) }) else {
            choice.isSilent(at: clock.now())
            return seen
        }
        let verdict = Self.verdict(kind, picture: seen, other: said, in: picture)
        choice.compared(verdict, picture: took, other: sight.seconds)
        return choice.current == .other && verdict != .onlyPicture || verdict == .onlyOther ? said : seen
    }

    /// Nil when it is late, empty or does not fit the picture.
    private func alone(
        _ kind: Kind, _ ticket: Int, _ picture: ColorPicture, _ area: PixelRect, _ choice: inout SourceChoice, since begin: Double
    ) -> [SeenWords]? {
        guard let sight = other.answer(to: ticket, until: begin + choice.patience) else {
            choice.failed(.other)
            return nil
        }
        guard let words = sight.words else {
            choice.isSilent(at: clock.now())
            return nil
        }
        self.said = words
        let said = Self.fitting(words, kind, area)
        // Where the next click goes there has to be something.
        guard let first = said.first(where: { kind == .lines || $0.number == said.compactMap(\.number).min() }), WordBoxes.hasInk(picture, in: first.box) else {
            // An empty page is no mistake if the picture is empty as well.
            let seen = fromPicture(kind, picture, area)
            if !seen.isEmpty { choice.failed(.other) }
            return seen
        }
        choice.read(in: sight.seconds)
        return said
    }

    private func fromPicture(_ kind: Kind, _ picture: ColorPicture, _ area: PixelRect) -> [SeenWords] {
        kind == .numbers ? reader.numbers(picture, in: area) : reader.lines(picture, in: area)
    }

    private static func fitting(_ words: [SeenWords], _ kind: Kind, _ area: PixelRect) -> [SeenWords] {
        words.filter { !$0.text.isEmpty && area.contains(x: $0.box.midX, y: $0.box.midY) && (kind == .lines || $0.number != nil) }
    }

    // MARK: - Who is right

    static func verdict(_ kind: Kind, picture seen: [SeenWords], other said: [SeenWords], in picture: ColorPicture) -> SourceChoice.Verdict {
        if said.isEmpty { return seen.isEmpty ? .nothing : .onlyPicture }
        let isThere = said.allSatisfy { WordBoxes.hasInk(picture, in: $0.box) }
        if seen.isEmpty { return kind == .numbers ? (isThere ? .onlyOther : .onlyPicture) : .onlyOther }
        if kind == .lines { return shared(seen, said) >= 0.6 ? .same : .onlyPicture }
        let missing = seen.contains { number in !said.contains { $0.box.padded(by: 8).containsMiddle(of: number.box) } }
        guard isThere, !missing else { return .onlyPicture }
        let isSame = said.count == seen.count && said.allSatisfy { one in seen.contains { $0.number == one.number && one.box.padded(by: 8).containsMiddle(of: $0.box) } }
        // The page is exact, so a number that the picture has read as another one is the picture's mistake.
        return isSame ? .same : .onlyOther
    }

    /// How many of the lines in the picture the other one has as well, at the same place. It may cut them in other ways, so one word of a line is enough.
    private static func shared(_ seen: [SeenWords], _ said: [SeenWords]) -> Double {
        func words(_ line: SeenWords) -> Set<Substring> { Set(line.text.lowercased().split { !$0.isLetter && !$0.isNumber }) }
        let lines = seen.map { ($0.box.padded(by: 8), words($0)) }.filter { !$0.1.isEmpty }, others = said.map { ($0.box.padded(by: 8), words($0)) }
        guard !lines.isEmpty else { return 1 }
        let found = lines.filter { box, line in
            others.contains { place, other in (place.containsMiddle(of: box) || box.containsMiddle(of: place)) && !line.isDisjoint(with: other) }
        }
        return Double(found.count) / Double(lines.count)
    }
}
