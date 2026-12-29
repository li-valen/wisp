import CoreGraphics
import WispCanvas

/// Every name, number and note of the finished picture, placed and inked once.
struct NameSheet: Sendable {
    private enum Metrics {
        /// Bare paper around letters that a line runs behind.
        static let halo: CGFloat = 2.5, axisHalo: CGFloat = 2
        static let note: CGFloat = 9
    }

    private(set) var tags: [NameTag] = []
    private(set) var plan: NamePlan
    /// The numbers of the axes, where no curve of the first picture runs through them. Until that is complete there are none.
    private(set) var axisNumbers: [InkMark] = []
    private(set) var halos: [InkMark] = []
    private(set) var marks: [String: [InkMark]] = [:]
    private let rows: [String: NumberRow]
    /// Halos by tag, for those that move.
    private var halosByTag: [String: InkMark] = [:]

    init(_ reel: Reel, _ painting: Painting, ink: [String: [InkMark]], axes: [InkMark], deeds: Deeds) {
        let (stage, room, figures) = (reel.stage, painting.brush.room, reel.still.figures)
        let named = figures.filter { stage.round(of: $0.id) < stage.round }
        rows = Dictionary(uniqueKeysWithValues: named.compactMap { figure in NumberRow(figure).map { (figure.id, $0) } })
        /// The ink of one round. An axis of a plot is a line like others, but squares are everywhere.
        func lines(_ round: Int) -> [InkMark] {
            figures.filter { !$0.isGrid && stage.round(of: $0.id) == round }.flatMap { ink[$0.id] ?? [] }
        }
        var map = InkMap(lines(0))
        let numbers = stage.round > 0 ? Self.numbers(axes.filter(\.isWords), clearOf: map) : []
        if room.kind == .plot { map.add(axes.filter { !$0.isWords }) }
        plan = NamePlan(in: room.page, taken: numbers.map { $0.bounds.insetBy(dx: 3, dy: 3) })
        var bodies: [CGRect] = []
        for round in 0 ..< max(stage.round, 0) {
            if round > 0 { map.add(lines(round)) }
            let own = named.filter { stage.round(of: $0.id) == round }
            bodies += own.compactMap { painting.body(of: $0, ink[$0.id] ?? []) }
            // What comes later cannot take a name away either.
            let known = figures.filter { stage.round(of: $0.id) <= round }
            let new = own.flatMap { NameTag.tags(for: $0, among: known, maps: reel.maps(after: $0.id), isChanging: reel.changing.contains($0.id), in: room) }
            tags += new
            plan.seat(new.compactMap { tag in name(tag, figures, painting, ink) }, ink: map, bodies: bodies)
        }
        map.add(lines(stage.round) + deeds.lines)
        // What was done to a shape is written like the numbers of the axes: it is there from the start, and stays.
        // Names keep clear of axes that nobody sees yet as well, or they would have to move when those come.
        axisNumbers = (stage.hasAxes ? numbers : []) + deeds.words
        inkAll(figures, painting, map)
    }

    private func name(_ tag: NameTag, _ figures: [Figure], _ painting: Painting, _ ink: [String: [InkMark]]) -> NamePlan.Name? {
        guard let figure = figures.first(where: { $0.id == tag.figure }), let shape = tag.shape(of: figure) else { return nil }
        guard let size = tag.words?.size ?? rows[tag.id]?.size else { return nil }
        let isNumber = tag.kind == .number
        return NamePlan.Name(
            id: tag.id, kind: tag.kind, size: size, spots: isNumber ? [] : painting.spots(shape), places: isNumber ? [] : painting.places(shape),
            area: painting.brush(of: figure).room.area, note: note(for: tag, figure, painting, ink[tag.figure] ?? [])
        )
    }

    /// An arrow of a sketch can have its words under the picture, where nothing is free beside it.
    private func note(for tag: NameTag, _ figure: Figure, _ painting: Painting, _ ink: [InkMark]) -> (middle: CGPoint, size: CGSize)? {
        guard painting.brush.room.kind == .sketch, tag.kind == .beside else { return nil }
        switch figure.form {
        case .arrow, .line, .path: break
        default: return nil
        }
        guard let course = ink.map(\.course).max(by: { $0.count < $1.count }), !course.isEmpty else { return nil }
        return (course[course.count / 2], Self.noteWords(tag).size)
    }

    private static func noteWords(_ tag: NameTag) -> InkWords { InkWords(StageLabel.text(tag.label), .tick) }

    /// Each number where it always is, or else at the next place that is free. When a line runs through all of them, the line is worth more than the
    /// number. A name of an axis has only one place, and stays.
    private static func numbers(_ marks: [InkMark], clearOf ink: InkMap) -> [InkMark] {
        marks.compactMap { mark in
            guard !mark.elsewhere.isEmpty else { return mark }
            return ([mark] + mark.elsewhere.compactMap(mark.words(at:))).first { option in
                let frame = option.bounds.insetBy(dx: 2, dy: 4)
                return ink.length(in: frame) == 0 && !marks.contains { $0.bounds != mark.bounds && $0.bounds.insetBy(dx: 1, dy: 3).intersects(frame) }
            }
        }
    }

    // MARK: - Ink

    private mutating func inkAll(_ figures: [Figure], _ painting: Painting, _ map: InkMap) {
        let (brush, isOnSquares) = (painting.brush, painting.brush.room.kind == .grid)
        for tag in tags {
            guard let figure = figures.first(where: { $0.id == tag.figure }), let seat = plan.seats[tag.id], let frame = plan.frames[tag.id] else { continue }
            marks[tag.id] = inked(tag, figure, seat, at: frame.origin, brush, words: tag.words)
            guard case let words? = tag.words, seat.isOnPicture else { continue }
            // Squares run through every name beside a thing. One inside of a shape stands on its color.
            guard map.length(in: frame.insetBy(dx: -1, dy: 3)) > 0 || isOnSquares && tag.kind == .beside else { continue }
            let color = painting.ground(at: CGPoint(x: frame.midX, y: frame.midY), under: figures)
            halosByTag[tag.id] = .halo(words, at: frame.origin, Metrics.halo, color)
        }
        halos = axisNumbers.compactMap { number in
            let box = number.bounds
            guard map.length(in: box.insetBy(dx: 2, dy: 4)) > 0 else { return nil }
            return number.halo(Metrics.axisHalo, painting.ground(at: CGPoint(x: box.midX, y: box.midY), under: figures))
        }
            + tags.compactMap { halosByTag[$0.id] }
    }

    private func inked(_ tag: NameTag, _ figure: Figure, _ seat: NamePlan.Seat, at corner: CGPoint, _ brush: Brush, words: InkWords?) -> [InkMark] {
        switch seat {
        case .row: return rows[tag.id]?.marks(figure, at: corner, brush) ?? []
        case let .noted(number, middle, row): return noted(tag, figure, number, middle, row, brush)
        case .at, .beside: return words.map { [.words($0, at: corner, brush.nameInk(figure))] } ?? []
        }
    }

    /// A small number on the line, and the same one in front of the words.
    private func noted(_ tag: NameTag, _ figure: Figure, _ number: Int, _ middle: CGPoint, _ row: CGRect, _ brush: Brush) -> [InkMark] {
        let (digit, words, ink) = (InkWords(String(number), .tick), Self.noteWords(tag), brush.nameInk(figure))
        func disc(_ place: CGPoint) -> [InkMark] {
            let box = CGRect(x: place.x - Metrics.note, y: place.y - Metrics.note, width: Metrics.note * 2, height: Metrics.note * 2)
            return [
                .fill(CGPath(ellipseIn: box.insetBy(dx: -2, dy: -2), transform: nil), brush.theme.paper), .fill(CGPath(ellipseIn: box, transform: nil), ink),
                .words(digit, at: CGPoint(x: place.x - digit.size.width / 2, y: place.y - digit.size.height / 2), brush.theme.paper),
            ]
        }
        return disc(middle) + disc(CGPoint(x: row.minX + Metrics.note, y: row.midY)) + [.words(words, at: CGPoint(x: row.maxX - words.size.width, y: row.midY - words.size.height / 2), ink)]
    }

    // MARK: - During a play

    /// The names at one moment, and the paper around them. What does not move is only looked up.
    func marks(
        at time: Double, _ figures: [String: Figure], _ play: NamePlay, arrived: Double, _ reel: Reel, _ painting: Painting
    ) -> (halos: [InkMark], words: [InkMark]) {
        var (paper, words) = (axisHalos, [InkMark]())
        for tag in tags {
            guard let figure = figures[tag.figure] else { continue }
            let presence = tag.presence(figure, arrived: arrived)
            guard presence > 0.004 else { continue }
            if arrived >= 1 || Self.isStill(tag, figure, reel) {
                paper += halosByTag[tag.id].map { [$0.faded(presence)] } ?? []
                words += (marks[tag.id] ?? []).map { $0.faded(presence) }
                continue
            }
            for (seat, strength) in play.seats(of: tag.id, at: time, arrived: arrived) where strength > 0.004 {
                guard let text = tag.words(figure, isDone: arrived >= 1), let frame = Self.frame(of: tag, figure, seat, text.size, painting) else {
                    if case let .row(frame) = seat { words += (rows[tag.id]?.marks(figure, at: frame.origin, painting.brush) ?? []).map { $0.faded(presence) } }
                    continue
                }
                words += inked(tag, figure, seat, at: frame.origin, painting.brush(of: figure), words: text).map { $0.faded(presence * strength) }
            }
        }
        return (paper, words)
    }

    private var axisHalos: [InkMark] { Array(halos.prefix(halos.count - halosByTag.count)) }

    /// A name on what a matrix has found stays, although the thing itself moves on, and the name of what became of it comes in its place.
    private static func isStill(_ tag: NameTag, _ figure: Figure, _ reel: Reel) -> Bool {
        guard !reel.runners.contains(tag.figure) else { return false }
        if case .span = figure.form { return true }
        return tag.host != .thing || figure.before == nil
    }

    /// Where a name is at this moment. Nil when its thing has left the paper.
    static func frame(of tag: NameTag, _ figure: Figure, _ seat: NamePlan.Seat, _ size: CGSize, _ painting: Painting) -> CGRect? {
        guard let shape = tag.shape(of: figure) else { return nil }
        let (spots, index, way): ([CGPoint], Int, CGVector)
        switch seat {
        case .row: return nil
        case let .noted(_, middle, _): return CGRect(origin: middle, size: .zero)
        case let .at(place): (spots, index, way) = (painting.places(shape), place, .zero)
        case let .beside(spot, side): (spots, index, way) = (painting.spots(shape), spot, side)
        }
        guard spots.indices.contains(index), painting.brush(of: figure).room.reach.contains(spots[index]) else { return nil }
        return NamePlan.frame(spots[index], way, size)
    }
}

extension NamePlan.Seat {
    /// Beside its thing, and not under the picture.
    var isOnPicture: Bool {
        switch self {
        case .at, .beside: return true
        case .row, .noted: return false
        }
    }
}
