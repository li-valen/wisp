import LiveWatchCore

/// Watches things light up and go out again, and says in which order. A value: it gets one picture after the other, with the time.
struct LightWatch {
    /// What was learned in earlier rounds.
    struct Known {
        /// How many lit up in each round.
        var rounds: [Int] = []
        /// The longest time from one to the next.
        var gap = 0.0
        /// Every place that was ever lit.
        var places: [PixelRect] = []

        /// Most of these games add one each round.
        fileprivate var expected: Int? {
            guard let last = rounds.last, rounds.count > 1, last - rounds[rounds.count - 2] == 1 else { return nil }
            return last + 1
        }
    }

    // How much a cell has to differ to be lit, and to be not quite out yet, and how many cells that has to be.
    private static let bright = (by: 120, cells: 25), dim = (by: 30, cells: 8)
    /// A page lights up what is clicked as well. That is no part of the next round. So long until nobody waits for that any more: pictures may come late.
    private static let echo = 0.3
    private static let waits = (first: 0.8, least: 0.12, most: 1.2, stays: 1.5)

    private(set) var known: Known
    /// Nothing is lit in this one.
    private let calm: ColorPicture
    private(set) var found: [PixelRect] = []
    /// When the last one went out.
    private(set) var lastOut = 0.0
    private let area: PixelRect
    private let lastClick: Double
    /// What was clicked, and whether it has been seen lit because of that.
    private var clicked: [(box: PixelRect, isLit: Bool)]
    private var lit: [PixelRect] = []
    private var lastLit = 0.0
    private var looked: (serial: Int, parts: (bright: [PixelRect], dim: [PixelRect]))?

    /// Whether what was clicked last may still be lit because of that, so that somebody has to look again also if nothing changes.
    var hasEcho: Bool { !clicked.isEmpty }

    /// - Parameter clicked: Where something was clicked a moment ago.
    init(_ known: Known, calm: ColorPicture, area: PixelRect, clicked: [PixelRect] = [], lastClick: Double = -.infinity) {
        (self.known, self.calm, self.area, self.clicked, self.lastClick) = (known, calm, area, clicked.map { ($0, false) }, lastClick)
    }

    /// Call it with each new picture, and again and again while none comes. True once the round is over.
    mutating func isOver(_ picture: ColorPicture, at now: Double) -> Bool {
        let (bright, dim) = parts(of: picture)
        clicked = clicked.compactMap { place, wasLit in
            let isLit = dim.contains { $0.containsMiddle(of: place) }
            return isLit || !wasLit && now - lastClick < Self.echo ? (place, isLit || wasLit) : nil
        }
        for box in bright where !lit.contains(where: { $0.containsMiddle(of: box) }) && !clicked.contains(where: { $0.box.containsMiddle(of: box) }) {
            goesOn(box, at: picture.at)
        }
        let still = lit.filter { box in dim.contains { $0.containsMiddle(of: box) } }
        if still.count < lit.count { lastOut = picture.at }
        lit = still
        return isOver(at: now)
    }

    /// What is lit, and what is not quite out. Once for each picture: it is asked again while none comes.
    private mutating func parts(of picture: ColorPicture) -> (bright: [PixelRect], dim: [PixelRect]) {
        if let looked, looked.serial == picture.serial { return looked.parts }
        let bright = LookFinder.changes(picture, calm, in: area, by: Self.bright.by).filter { $0.count >= Self.bright.cells && $0.box.area < area.area / 4 }.map(\.box)
        let dim = LookFinder.changes(picture, calm, in: area, by: Self.dim.by).filter { $0.count >= Self.dim.cells }.map(\.box)
        looked = (picture.serial, (bright, dim))
        return (bright, dim)
    }

    private mutating func goesOn(_ box: PixelRect, at moment: Double) {
        if !found.isEmpty { known.gap = max(known.gap, moment - lastLit) }
        lastLit = moment
        lit.append(box)
        found.append(box)
        if !known.places.contains(where: { $0.containsMiddle(of: box) }), let place = box.padded(by: 4).intersection(area) { known.places.append(place) }
    }

    private mutating func isOver(at now: Double) -> Bool {
        guard !found.isEmpty else { return false }
        if lit.isEmpty {
            if let expected = known.expected { return found.count >= expected || now - lastOut > Self.waits.most }
            let rest = known.gap > 0 ? max(Self.waits.least, known.gap * 1.4 - (lastOut - lastLit)) : Self.waits.first
            return now - lastOut > rest
        }
        // Lit when it began, and it stays: that is all there is to see, and what was taken for calm was not. The next round begins with this picture.
        guard known.rounds.isEmpty, now - lastLit > Self.waits.stays else { return false }
        lastOut = lastLit
        return true
    }

    /// For the next round.
    var learned: Known {
        var next = known
        next.rounds.append(found.count)
        return next
    }
}
