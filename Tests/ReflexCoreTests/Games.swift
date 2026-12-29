import LiveWatchCore
@testable import ReflexCore

/// A target that jumps elsewhere when it is hit.
struct AimGame: MadeUpGame {
    var dice = Dice(7), hits = 0, misses = 0, jumpedAt = 0.0, times: [Double] = []
    var target = PixelRect(x: 350, y: 180, width: 60, height: 60)
    let most: Int
    init(_ most: Int = 31) { self.most = most }
    var shapes: [Shape] { hits < most ? [Shape(box: target, color: .white)] : [Self.button("Try again")] }
    mutating func pressed(_ x: Int, _ y: Int, at now: Double) {
        guard hits < most else { return }
        guard target.contains(x: x, y: y) else { misses += 1; return }
        if hits > 0 { times.append(now - jumpedAt) }
        (hits, jumpedAt) = (hits + 1, now)
        target = PixelRect(x: 20 + dice.roll(700), y: 60 + dice.roll(330), width: 60, height: 60)
    }
}

/// Numbers on tiles, which turn blank after the first click.
struct OrderGame: MadeUpGame {
    enum Page { case start, board, between, over }
    var page = Page.start, count: Int, next = 1, strikes = 0, dice = Dice(3), cells: [Int] = [], rounds = 0, startedAt = 0.0, isPainted = false, hasButtons = true
    /// The level and the strikes stand beside the board, in small.
    var hasCounters = false
    /// So long the first board takes no clicks, as on a page that is still being loaded.
    var deafFor = 0.0
    let last: Int
    init(from first: Int, to last: Int) { (count, self.last) = (first, last) }

    private func box(_ index: Int) -> PixelRect { PixelRect(x: 20 + cells[index] % 13 * 58, y: 50 + cells[index] / 13 * 58, width: 48, height: 48) }

    var shapes: [Shape] {
        switch page {
        case .start: return hasButtons ? [Self.button("Start")] : [Shape(box: PixelRect(x: 300, y: 100, width: 200, height: 40), color: .ground, text: "Ready")]
        case .between: return [
            Shape(box: PixelRect(x: 380, y: 140, width: 60, height: 50), color: .ground, text: "\(count)", isPainted: isPainted),
            Shape(box: PixelRect(x: 380, y: 240, width: 60, height: 50), color: .ground, text: "\(strikes)", isPainted: isPainted), Self.button("Continue"),
        ]
        case .over: return [Shape(box: PixelRect(x: 380, y: 200, width: 60, height: 50), color: .ground, text: "\(count)", isPainted: isPainted), Self.button("Try again")]
        case .board:
            return (next...count).map { number in
                Shape(box: box(number - 1), color: next == 1 ? .tile : .white, text: next == 1 ? "\(number)" : "", isButton: true, isPainted: isPainted)
            } + (hasCounters ? counters : [])
        }
    }

    private var counters: [Shape] {
        [(700, "\(count)"), (740, "\(strikes)"), (770, "3")].map { Shape(box: PixelRect(x: $0.0, y: 42, width: 12, height: 8), color: .ground, text: $0.1, isPainted: isPainted) }
    }

    private mutating func begin(at now: Double) {
        var all = Array(0..<91)
        for index in all.indices { all.swapAt(index, index + dice.roll(all.count - index)) }
        (cells, page, next, startedAt) = (all, .board, 1, now)
    }

    mutating func cameTooEarly() { if page == .board { (strikes, page) = (strikes + 1, strikes > 1 ? .over : .between) } }

    mutating func pressed(_ x: Int, _ y: Int, at now: Double) {
        switch page {
        case .start, .between: if Self.button("").box.contains(x: x, y: y) || !hasButtons { begin(at: now) }
        case .over: break
        case .board:
            if rounds == 0, now < startedAt + deafFor { return }
            guard let hit = (next...count).first(where: { box($0 - 1).contains(x: x, y: y) }) else { return }
            guard hit == next else {
                strikes += 1
                return page = strikes > 2 ? .over : .between
            }
            next += 1
            guard next > count else { return }
            (rounds, count) = (rounds + 1, count + 1)
            if count > last { page = .over } else if hasButtons { page = .between } else { begin(at: now) }
        }
    }
}

/// Squares that light up one after the other, one more each round.
struct LightsGame: MadeUpGame {
    var hasBegun = false, dice = Dice(5), row: [Int] = [], at = 0, showsFrom = Double.infinity, isOpen = false, openedAt = 0.0, waits: [Double] = [], echo: (Int, Double)?
    var early = 0, isLost = false
    var level: Int { row.count }
    let most: Int
    /// How long each is lit, and how long it is dark in between.
    var lit = 0.3, dark = 0.2
    /// From the end of the last one until it takes clicks.
    var opensAfter = 0.2
    /// The same square again and again.
    var isAlwaysTheSame = false
    /// From the first click to the first light.
    var begins = 0.5
    /// In that round no click is right.
    var cheatsAt: Int?
    /// Clicks on the page that says how it went.
    private(set) var afterEnd = 0
    private(set) var now = 0.0
    init(_ most: Int) { self.most = most }

    private func box(_ index: Int) -> PixelRect { PixelRect(x: 230 + index % 3 * 115, y: 90 + index / 3 * 115, width: 100, height: 100) }

    private var litNow: Int? {
        if let echo, now < echo.1 { return echo.0 }
        let since = now - showsFrom, each = lit + dark
        guard since >= 0, since < each * Double(row.count), since.truncatingRemainder(dividingBy: each) < lit else { return nil }
        return row[Int(since / each)]
    }

    var shapes: [Shape] {
        if isLost { return [Shape(box: PixelRect(x: 250, y: 90, width: 300, height: 90), color: .ground, text: "Level \(row.count)"), Self.button("Save score", 270), Self.button("Try again", 420)] }
        guard hasBegun else { return [Self.button("Start")] }
        return (0..<9).map { Shape(box: box($0), color: litNow == $0 ? .white : .tile) } + [Shape(box: PixelRect(x: 330, y: 44, width: 120, height: 30), color: .ground, text: "Level \(row.count)")]
    }

    private mutating func nextRound(at now: Double) {
        guard row.count < most else { isOpen = false; showsFrom = .infinity; return }
        row.append(isAlwaysTheSame ? 4 : dice.roll(9))
        (showsFrom, isOpen, at) = (now + (row.count == 1 ? begins : 0.5), false, 0)
    }

    mutating func tick(at now: Double) {
        self.now = now
        if hasBegun, !isOpen, now >= showsFrom + (lit + dark) * Double(row.count) - dark + opensAfter { (isOpen, openedAt, showsFrom) = (true, now, .infinity) }
    }

    mutating func pressed(_ x: Int, _ y: Int, at now: Double) {
        guard hasBegun else { hasBegun = true; return nextRound(at: now) }
        if isLost { afterEnd += 1 }
        guard isOpen, let hit = (0..<9).first(where: { box($0).contains(x: x, y: y) }) else { early += 1; return }
        if at == 0 { waits.append(now - openedAt) }
        guard hit == row[at], cheatsAt != row.count else { isLost = true; return }
        (at, echo) = (at + 1, (hit, now + 0.12))
        if at == row.count { nextRound(at: now + 0.3) }
    }
}

/// Click to begin, wait while it is red, click when it is green.
struct SignalGame: MadeUpGame {
    enum Page { case ready, wait, go, over }
    var page = Page.ready, until = 0.0, dice = Dice(11), times: [Double] = [], early = 0, goesOn = false
    /// A green sign that is there all the time.
    var hasSign = false
    var ground: PixelColor { .ground }
    var shapes: [Shape] {
        let color: PixelColor = switch page { case .ready, .over: .ground; case .wait: .scarlet; case .go: .leaf }
        return [Shape(box: PixelRect(x: 0, y: 40, width: 800, height: 420), color: color, text: "")] + (hasSign ? [Shape(box: PixelRect(x: 10, y: 50, width: 60, height: 30), color: .leaf)] : [])
    }
    private mutating func wait(at now: Double) { (page, until) = (.wait, now + 0.9 + Double(dice.roll(1_800)) / 1_000) }
    mutating func tick(at now: Double) { if page == .wait, now >= until { (page, until) = (.go, now) } }
    mutating func pressed(_ x: Int, _ y: Int, at now: Double) {
        switch page {
        case .ready: wait(at: now)
        case .wait: early += 1
        case .go:
            times.append(now - until)
            if times.count == 5 { page = .over } else if goesOn { wait(at: now) } else { page = .ready }
        case .over: break
        }
    }
}

/// Something that comes after a while: a button, or a free place.
struct LaterGame: MadeUpGame {
    let at: Double, later: Shape
    var always: [Shape] = []
    private(set) var isThere = false, pressedAt: Double?
    var others = 0
    /// What gets another color at the same moment.
    var paler: PixelRect?
    init(_ later: Shape, at: Double, always: [Shape] = []) { (self.later, self.at, self.always) = (later, at, always) }
    var shapes: [Shape] {
        let around = always.map { shape in isThere && shape.box == paler ? Shape(box: shape.box, color: .sky, text: shape.text) : shape }
        return around + (isThere && pressedAt == nil ? [later] : [])
    }
    mutating func tick(at now: Double) { if now >= at { isThere = true } }
    mutating func pressed(_ x: Int, _ y: Int, at now: Double) {
        if isThere, pressedAt == nil, later.box.contains(x: x, y: y) { pressedAt = now } else { others += 1 }
    }
}

/// A number that is shown for a moment, and then a field for it. One digit more each round.
struct RecallGame: MadeUpGame {
    enum Page { case start, shown, asked, right, over }
    var page = Page.start, number = "", since = 0.0, field = "", coming = "", rounds = 0, dice = Dice(9), rests: [Double] = []
    let most: Int
    /// A busy page draws a picture for every letter.
    var isBusy = false
    /// Each number begins with the one before it.
    var isGrowing = false
    init(_ most: Int) { self.most = most }

    private static func line(_ text: String, _ y: Int, height: Int = 60) -> Shape { Shape(box: PixelRect(x: 250, y: y, width: 300, height: height), color: .ground, text: text) }

    var shapes: [Shape] {
        switch page {
        case .start: return [Self.button("Start")]
        case .shown: return [Self.line(number, 180), Self.line("Level \(rounds + 1)", 60, height: 20)]
        case .asked: return [Self.line("What was the number?", 80, height: 30), Shape(box: PixelRect(x: 250, y: 180, width: 300, height: 60), color: field.isEmpty ? .tile : .black, text: field)]
        case .right: return [Self.line("Right", 180), Self.button("Next")]
        case .over: return [Self.line("Level \(rounds)", 180), Self.button("Try again")]
        }
    }

    private mutating func show(at now: Double) {
        number = isGrowing ? number + String(rounds + 1) : (0...rounds).map { _ in String(1 + dice.roll(9)) }.joined()
        (page, since, field) = (.shown, now, "")
    }

    mutating func tick(at now: Double) {
        if page == .shown, now > since + 1 { (page, since) = (.asked, now) }
        if !coming.isEmpty { take(String(coming.removeFirst())) }
    }

    mutating func typed(_ text: String, at now: Double) {
        guard page == .asked else { return }
        if field.isEmpty { rests.append(now - since) }
        if isBusy { coming += text } else { take(text) }
    }

    private mutating func take(_ text: String) {
        guard text == "\n" else { return field += text }
        guard field == number else { return page = .over }
        rounds += 1
        page = rounds == most ? .over : .right
    }

    mutating func pressed(_ x: Int, _ y: Int, at now: Double) {
        if page == .start || page == .right, Self.button("").box.contains(x: x, y: y) { show(at: now) }
    }
}

/// The same game on a page where something else never stands still, such as an advertisement.
struct BesideAnAd<Game: MadeUpGame>: MadeUpGame {
    var game: Game, step = 0
    init(_ game: Game) { self.game = game }
    var ground: PixelColor { game.ground }
    var shapes: [Shape] { game.shapes + [Shape(box: PixelRect(x: 20 + step % 40 * 8, y: 425, width: 40, height: 26), color: .scarlet)] }
    mutating func pressed(_ x: Int, _ y: Int, at now: Double) { game.pressed(x, y, at: now) }
    mutating func typed(_ text: String, at now: Double) { game.typed(text, at: now) }
    mutating func cameTooEarly() { game.cameTooEarly() }
    mutating func tick(at now: Double) {
        game.tick(at: now)
        step += 1
    }
}

/// A page that rings what was pressed at once, and shows only a moment later what has come of it.
struct SlowToDraw<Game: MadeUpGame>: MadeUpGame {
    private static var lag: Double { 0.045 }
    var game: Game, waiting: [(x: Int, y: Int, at: Double)] = [], ring: PixelRect?
    init(_ game: Game) { self.game = game }
    var ground: PixelColor { game.ground }
    var shapes: [Shape] { game.shapes + (ring.map { [Shape(box: $0, color: .white)] } ?? []) }
    mutating func pressed(_ x: Int, _ y: Int, at now: Double) {
        if waiting.isEmpty { ring = PixelRect(x: x - 24, y: y - 27, width: 48, height: 3) }
        waiting.append((x, y, now))
    }
    mutating func tick(at now: Double) {
        guard let first = waiting.first, now - first.at >= Self.lag else { return }
        for one in waiting { game.pressed(one.x, one.y, at: now) }
        (waiting, ring) = ([], nil)
    }
}

/// A page that draws the first of several clicks at once and the others only a moment later.
struct DrawsInParts<Game: MadeUpGame>: MadeUpGame {
    private static var lag: Double { 0.05 }
    var game: Game, waiting: [(x: Int, y: Int, at: Double)] = [], first = -1.0
    init(_ game: Game) { self.game = game }
    var ground: PixelColor { game.ground }
    var shapes: [Shape] { game.shapes }
    mutating func pressed(_ x: Int, _ y: Int, at now: Double) {
        if waiting.isEmpty, now - first > Self.lag { (first, _) = (now, game.pressed(x, y, at: now)) } else { waiting.append((x, y, now)) }
    }
    mutating func tick(at now: Double) {
        guard !waiting.isEmpty, now - first >= Self.lag else { return }
        for one in waiting { game.pressed(one.x, one.y, at: now) }
        waiting = []
    }
}
