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
            }
        }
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
        guard hasBegun, !isLost else { return [Self.button(isLost ? "Try again" : "Start")] }
        return (0..<9).map { Shape(box: box($0), color: litNow == $0 ? .white : .tile) } + [Shape(box: PixelRect(x: 330, y: 44, width: 120, height: 30), color: .ground, text: "Level \(row.count)")]
    }

    private mutating func nextRound(at now: Double) {
        guard row.count < most else { isOpen = false; showsFrom = .infinity; return }
        row.append(dice.roll(9))
        (showsFrom, isOpen, at) = (now + 0.5, false, 0)
    }

    mutating func tick(at now: Double) {
        self.now = now
        if hasBegun, !isOpen, now >= showsFrom + (lit + dark) * Double(row.count) - dark + opensAfter { (isOpen, openedAt, showsFrom) = (true, now, .infinity) }
    }

    mutating func pressed(_ x: Int, _ y: Int, at now: Double) {
        guard hasBegun else { hasBegun = true; return nextRound(at: now) }
        guard isOpen, let hit = (0..<9).first(where: { box($0).contains(x: x, y: y) }) else { early += 1; return }
        if at == 0 { waits.append(now - openedAt) }
        guard hit == row[at] else { isLost = true; return }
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
    init(_ later: Shape, at: Double, always: [Shape] = []) { (self.later, self.at, self.always) = (later, at, always) }
    var shapes: [Shape] { always + (isThere && pressedAt == nil ? [later] : []) }
    mutating func tick(at now: Double) { if now >= at { isThere = true } }
    mutating func pressed(_ x: Int, _ y: Int, at now: Double) {
        if isThere, pressedAt == nil, later.box.contains(x: x, y: y) { pressedAt = now } else { others += 1 }
    }
}
