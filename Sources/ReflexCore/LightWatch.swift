import LiveWatchCore

/// Watches things light up and go out again, and says in which order. A value: it gets one picture after the other, with the time.
///
/// Much else changes on a page: it takes a moment to build what comes after "Start", an ad appears, a counter goes on. A light is what goes out again and leaves
/// everything as it was. Whatever has changed and stays belongs to the ground from then on, and the lights of a game are as large as each other.
struct LightWatch {
    struct Size: Equatable {
        let width: Int, height: Int
        init(_ box: PixelRect) { (width, height) = (box.width, box.height) }
        func isLike(_ box: PixelRect) -> Bool { Self.isNear(box.width, width) && Self.isNear(box.height, height) }
        private static func isNear(_ one: Int, _ other: Int) -> Bool { abs(one - other) <= max(8, other * 3 / 10) }
    }

    /// What was learned in earlier rounds.
    struct Known {
        /// How many lit up in each round.
        var rounds: [Int] = []
        /// The longest time from one to the next.
        var gap = 0.0
        /// Every place that was ever lit.
        var places: [PixelRect] = []
        /// How large the lights are.
        var size: Size?
        /// What came and went as well and was none, such as an ad that moves.
        var others: [PixelRect] = []

        /// Most of these games add one each round.
        fileprivate var expected: Int? {
            guard let last = rounds.last, rounds.count > 1, last - rounds[rounds.count - 2] == 1 else { return nil }
            return last + 1
        }
    }

    private struct Light {
        var box: PixelRect
        let at: Double
        /// What it looked like in the middle while it was lit.
        var color: PixelColor
        /// Whether there were others that looked just like it, as the squares of a board. That is a better sign of a light than its size.
        var isOneOfMany: Bool
        /// When it was out again.
        var out: Double?
        var seconds: Double { (out ?? at) - at }
    }

    // How much a cell has to differ to be lit, and to be not quite out yet, and how many cells that has to be.
    private static let bright = (by: 120, cells: 25), dim = (by: 30, cells: 8)
    /// A page lights up what is clicked as well. That is no part of the next round. So long until nobody waits for that any more: pictures may come late.
    private static let echo = 0.3
    /// Some stay marked until the next round. What looks different for longer than that is another board.
    private static let marked = 1.0
    private static let waits = (first: 0.8, least: 0.12, most: 1.2, stays: 1.5)
    /// A tile that turns around like a card is as thin as a line for a moment. That is not out.
    private static let turns = 0.06
    /// What stands still for so long has not come to go again. So much longer than any light it may be there until the round goes on without it.
    private static let still = 0.1, stuck = (least: 0.5, times: 2.0)

    private(set) var known: Known
    /// How it looks when nothing is lit.
    private var calm: ColorPicture
    private var lights: [Light] = []
    /// When the last one went out.
    private(set) var lastOut = 0.0
    private let area: PixelRect
    private let lastClick: Double
    /// What was clicked, and whether it has been seen lit because of that.
    private var clicked: [(box: PixelRect, isLit: Bool)]
    private var looked: (serial: Int, parts: (bright: [PixelRect], dim: [PixelRect]))?
    /// A picture from a moment ago, to see what stands still.
    private var older: (picture: ColorPicture, at: Double)?
    /// Something has changed that is no light, so there may be another page by now.
    private(set) var hasMoved = false

    /// Whether it has to be asked again also while no picture comes: what was clicked may still be lit because of that, or something has to stand still first.
    var isUnsettled: Bool { !clicked.isEmpty || !lights.isEmpty || !(looked?.parts.dim.isEmpty ?? true) }
    /// No light so far. Something else may come and go for ever.
    var isIdle: Bool { chosen.isEmpty }
    var found: [PixelRect] { chosen.map(\.box) }

    /// - Parameter clicked: Where something was clicked a moment ago.
    init(_ known: Known, calm: ColorPicture, area: PixelRect, clicked: [PixelRect] = [], lastClick: Double = -.infinity) {
        (self.known, self.calm, self.area, self.clicked, self.lastClick) = (known, calm, area, clicked.map { ($0, false) }, lastClick)
    }

    /// Call it with each new picture, and again and again while none comes. True once the round is over.
    mutating func isOver(_ picture: ColorPicture, at now: Double) -> Bool {
        settle(picture, at: now)
        let (bright, dim) = parts(of: picture)
        clicked = clicked.compactMap { place, wasLit in
            let isLit = dim.contains { $0.containsMiddle(of: place) }
            return isLit && now - lastClick < Self.marked || !wasLit && now - lastClick < Self.echo ? (place, isLit || wasLit) : nil
        }
        for box in bright where !clicked.contains(where: { $0.box.containsMiddle(of: box) }) {
            if let index = lights.firstIndex(where: { $0.out == nil && ($0.box.containsMiddle(of: box) || box.containsMiddle(of: $0.box)) }) {
                guard lights[index].box.grows(into: box) else { continue }
                let whole = lights[index].box.union(box)
                (lights[index].box, lights[index].color) = (whole, picture.color(whole.midX, whole.midY))
                // A tile that turns shows the ground above and below at first, and that is one light.
                lights = lights.enumerated().filter { $0.offset == index || $0.element.out != nil || !whole.contains($0.element.box) }.map(\.element)
            } else if let index = lights.firstIndex(where: { $0.box.containsMiddle(of: box) && picture.at - ($0.out ?? -.infinity) < Self.turns }) {
                lights[index].out = nil
            } else {
                lights.append(Light(box: box, at: picture.at, color: picture.color(box.midX, box.midY), isOneOfMany: false))
            }
        }
        for index in lights.indices where lights[index].out == nil {
            let box = lights[index].box
            guard !dim.contains(where: { $0.containsMiddle(of: box) }), picture.shows(calm, in: box) else { continue }
            lights[index].out = picture.at
            lights[index].isOneOfMany = LookFinder.isOneOfMany(calm, box, in: area)
        }
        return hasEnded(picture, at: now)
    }

    /// What is lit, and what is not quite out. Once for each picture: it is asked again while none comes.
    private mutating func parts(of picture: ColorPicture) -> (bright: [PixelRect], dim: [PixelRect]) {
        if let looked, looked.serial == picture.serial { return looked.parts }
        let bright = LookFinder.changes(picture, calm, in: area, by: Self.bright.by).filter { $0.count >= Self.bright.cells && $0.box.area < area.area / 4 }.map(\.box)
        let dim = LookFinder.changes(picture, calm, in: area, by: Self.dim.by).filter { $0.count >= Self.dim.cells }.map(\.box)
        looked = (picture.serial, (bright, dim))
        return (bright, dim)
    }

    // MARK: - What is no light

    /// Whatever has changed, is not lit and stands still belongs to the ground.
    private mutating func settle(_ picture: ColorPicture, at now: Double) {
        guard let old = older else { return older = (picture, now) }
        guard now - old.at >= Self.still else { return }
        older = (picture, now)
        goesOutOnAnotherBoard(picture, old.picture)
        drops(picture, pageChange(before: old.at, picture))
        let lit = lights.filter { $0.out == nil }.map(\.box) + clicked.map(\.box), changed = parts(of: picture).dim.filter { part in !lit.contains { $0.contains(part) || $0.containsMiddle(of: part) } }
        belongsToGround(changed.filter { picture.shows(old.picture, in: $0) }, picture)
    }

    /// The next level can have another board, and then nothing goes back to what was there before. What is lit no more, stands still and looks like the others around it
    /// is out as well.
    private mutating func goesOutOnAnotherBoard(_ picture: ColorPicture, _ old: ColorPicture) {
        for index in lights.indices where lights[index].out == nil {
            let light = lights[index], (x, y) = (light.box.midX, light.box.midY)
            guard picture.color(x, y).distance(to: light.color) > Self.bright.by, picture.shows(old, in: light.box), LookFinder.isOneOfMany(picture, light.box, in: area) else { continue }
            (lights[index].out, lights[index].isOneOfMany) = (old.at, true)
            belongsToGround([light.box], picture)
        }
    }

    /// Whatever came in one picture with something much larger, or with others of other sizes, was drawn by the page as it built itself. Lights that come together
    /// are as large as each other.
    private func pageChange(before moment: Double, _ picture: ColorPicture) -> (Light) -> Bool {
        let groups = Dictionary(grouping: lights.filter { $0.out == nil && $0.at <= moment }, by: \.at), area = area
        return { light in
            guard light.out == nil, let group = groups[light.at], let largest = group.max(by: { $0.box.area < $1.box.area }) else { return false }
            let large = group.filter { $0.box.area * 4 >= largest.box.area }
            guard light.box.area * 4 < largest.box.area || !large.allSatisfy({ Size(largest.box).isLike($0.box) }) else { return false }
            // A square of the board can go out in the very moment in which a text moves down.
            return !LookFinder.isOneOfMany(picture, light.box, in: area)
        }
    }

    private mutating func belongsToGround(_ boxes: [PixelRect], _ picture: ColorPicture) {
        guard !boxes.isEmpty else { return }
        // Around something that hangs together there can be a box as large as the page, with a light in it.
        calm = calm.showing(picture, at: boxes, but: lights.filter { $0.out == nil }.map(\.box) + clicked.map(\.box))
        (looked, hasMoved) = (nil, true)
    }

    /// Those that are no lights after all.
    private mutating func drops(_ picture: ColorPicture, _ isNone: (Light) -> Bool) {
        let none = lights.filter(isNone)
        lights.removeAll(where: isNone)
        belongsToGround(none.map(\.box), picture)
    }

    /// The lights among all that has come and gone: as large as in the rounds before, or as each other.
    private var chosen: [Light] {
        let gone = lights.filter { $0.out != nil }, all = gone.isEmpty ? lights : gone, many = all.filter(\.isOneOfMany)
        if let size = known.size {
            let same = lights.filter { size.isLike($0.box) }
            // Another board can have larger squares, and the first one may have been seen only in part.
            if !same.isEmpty || many.isEmpty { return same }
        }
        guard let largest = (many.isEmpty ? all : many).max(by: { $0.box.area < $1.box.area }) else { return [] }
        return lights.filter { Size(largest.box).isLike($0.box) }
    }

    // MARK: - The end of a round

    private mutating func hasEnded(_ picture: ColorPicture, at now: Double) -> Bool {
        guard !lights.isEmpty else { return false }
        let all = chosen, gone = all.filter { $0.out != nil }, lit = all.filter { $0.out == nil }
        guard let last = gone.map(\.at).max(), let out = gone.compactMap(\.out).max() else { return neverWentOut(picture, at: now) }
        lastOut = out
        // Something else has come up meanwhile and stays.
        let longest = max(Self.stuck.least, (gone.map(\.seconds).max() ?? 0) * Self.stuck.times)
        guard lit.allSatisfy({ now - $0.at > longest }) else { return false }
        let gap = max(known.gap, zip(all, all.dropFirst()).map { $1.at - $0.at }.max() ?? 0)
        if let expected = known.expected {
            guard gone.count >= expected || now - lastOut > Self.waits.most else { return false }
        } else {
            guard now - lastOut > (gap > 0 ? max(Self.waits.least, gap * 1.4 - (lastOut - last)) : Self.waits.first) else { return false }
        }
        drops(picture) { $0.out == nil }
        known.others = (known.others + lights.map(\.box).filter { box in !all.contains { $0.box == box } }).suffix(60)
        (lights, known.gap) = (gone, gap)
        return true
    }

    /// Lit when it began, and it stays: that is all there is to see, and what was taken for calm was not. By now it looks like the others around it. The next round
    /// begins with this picture.
    private mutating func neverWentOut(_ picture: ColorPicture, at now: Double) -> Bool {
        guard let last = lights.map(\.at).max(), now - last > Self.waits.stays else { return false }
        let area = area
        drops(picture) { !LookFinder.isOneOfMany(picture, $0.box, in: area) }
        guard known.rounds.isEmpty, !lights.isEmpty else {
            drops(picture) { _ in true }
            return false
        }
        lastOut = last
        return true
    }

    /// For the next round.
    var learned: Known {
        var next = known
        next.rounds.append(found.count)
        // Many a board gets finer from round to round.
        if let largest = found.max(by: { $0.area < $1.area }) {
            if let size = next.size, abs(size.width - largest.width) * 10 > size.width { next.places = [] }
            next.size = Size(largest)
        }
        for box in found where !next.places.contains(where: { $0.containsMiddle(of: box) }) { if let place = box.padded(by: 4).intersection(area) { next.places.append(place) } }
        return next
    }
}
