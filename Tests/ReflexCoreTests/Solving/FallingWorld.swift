import CoreGraphics
import Foundation
import LiveWatchCore
import WispHandsCore
@testable import ReflexCore

/// How a made-up game of falling pieces looks and behaves.
struct FallingStyle {
    enum Ghost { case none, pale, outline, gray }
    var cell = 30, ground = PixelColor(red: 16, green: 18, blue: 24), other: PixelColor?, line: PixelColor? = PixelColor(red: 44, green: 46, blue: 56)
    var colors = [0x00E5E5, 0xE5E500, 0xA020E0, 0x20D040, 0xE03030, 0x3050E0, 0xE58A10].map { PixelColor(red: $0 >> 16, green: $0 >> 8 & 255, blue: $0 & 255) }
    var ghost = Ghost.pale
    /// Full rows light up for so long before they go.
    var flash = 0.3
    var keys = ["left": "left", "right": "right", "turn": "up", "drop": "space"]
    /// The drop key only brings it one row down.
    var isSoft = false
    /// One of so many keys gets lost.
    var loses = 0
    /// Seconds for a row at the beginning, and how much faster it gets with every ten rows.
    var row = 0.8, faster = 0.85
    /// The page looks at the keys once a frame, so one that goes up at once seems to stay down, and drops the next piece as well.
    var sticks = false
    /// The page looks at the keys once a frame, and takes only those that are down then.
    var asksForKeys = false
    /// Light that fades where a piece came down, and new pieces that come in from above row by row.
    var hasTrail = false, comesIn = false
    /// New pieces begin above the board, where nobody sees them.
    var hides = false
    var showsNext = false, extraRows = 0
    var shapes = FallingStyle.four

    static let four = [["####"], ["##", "##"], [".#.", "###"], [".##", "##."], ["##.", ".##"], ["#..", "###"], ["..#", "###"]]
}

/// The page, the screen and the clock for a game in which pieces fall. The truth is in here, and the program gets nothing but pictures, 15 ms late.
final class FallingWorld: ReflexClock, ReflexEyes, PictureReading, ReflexActing, @unchecked Sendable {
    let style: FallingStyle, rows = 20, columns = 10, area = PixelRect(x: 0, y: 0, width: 560, height: 700)
    private(set) var time = 0.0, newest: ColorPicture?
    private(set) var cells: [[Int]], piece: [(r: Int, c: Int)] = [], kind = 0, following = 0, middle = (r: 0.0, c: 0.0)
    private(set) var lines = 0, pieces = 0, isOver = false, pressed = 0, spawned: [Double] = [], diedAt = 0.0
    var isAllowed: () throws -> Void = {}
    /// The game ends as soon as so many rows have gone.
    var goal = Int.max
    private var dice: Dice, serial = 0, frame = 0, isDirty = true, due = 0.0, lit: (rows: [Int], until: Double)?, coming: [(picture: ColorPicture, at: Double)] = [], bag: [Int] = []

    init(_ style: FallingStyle, seed: Int = 1) {
        (self.style, dice) = (style, Dice(UInt64(seed)))
        cells = Array(repeating: Array(repeating: -1, count: columns), count: rows)
        following = roll()
        spawn()
        advance(to: 0.1)
    }

    var rowTime: Double { style.row * pow(style.faster, Double(lines / 10)) }

    func call(_ more: String = "") -> String {
        let half = style.cell / 2, keys = style.keys.map { "\($0.key):\"\($0.value)\"" }.joined(separator: ",")
        let see = Array(repeating: "\"..........\"", count: rows).joined(separator: ",")
        return "play({what:\"falling\",against:\"nobody\",from:[\(60 + half + 3),\(40 + half - 3)],to:[\(60 + 9 * style.cell + half - 2),\(40 + 19 * style.cell + half + 3)],see:[\(see)],keys:{\(keys)},\(style.showsNext ? "next:[400,60,140,100]," : "")say:\"# rows.\"\(more)})"
    }

    // MARK: - The game

    private func roll() -> Int {
        if bag.isEmpty { bag = Array(style.shapes.indices) }
        return bag.remove(at: dice.roll(bag.count))
    }

    private func spawn() {
        (kind, following) = (following, roll())
        let shape = style.shapes[kind], wide = shape[0].count, left = (columns - wide) / 2
        piece = shape.enumerated().flatMap { r, row in row.enumerated().filter { $0.element == "#" }.map { (r, left + $0.offset) } }
        let above = style.hides ? shape.count : style.comesIn ? shape.count - 1 : 0
        piece = piece.map { ($0.r - above, $0.c) }
        middle = wide == 4 ? (0.5, Double(left) + 1.5) : wide == 2 ? (0.5, Double(left) + 0.5) : (1, Double(left) + 1)
        middle.r -= Double(above)
        (due, isDirty) = (time + rowTime, true)
        spawned.append(time)
        if !fits(piece) { (isOver, diedAt) = (true, time) }
    }

    private func fits(_ all: [(r: Int, c: Int)]) -> Bool { all.allSatisfy { $0.r < rows && (0..<columns).contains($0.c) && ($0.r < 0 || cells[$0.r][$0.c] < 0) } }

    @discardableResult private func move(_ down: Int, _ across: Int) -> Bool {
        let next = piece.map { (r: $0.r + down, c: $0.c + across) }
        guard fits(next) else { return false }
        (piece, middle, isDirty) = (next, (middle.r + Double(down), middle.c + Double(across)), true)
        return true
    }

    private func turn() {
        let next = piece.map { (r: Int((middle.r + Double($0.c) - middle.c).rounded()), c: Int((middle.c - Double($0.r) + middle.r).rounded())) }
        for aside in [0, -1, 1, -2, 2] where fits(next.map { ($0.r, $0.c + aside) }) {
            (piece, middle.c, isDirty) = (next.map { ($0.r, $0.c + aside) }, middle.c + Double(aside), true)
            return
        }
    }

    private func lies() {
        for cell in piece where cell.r >= 0 { cells[cell.r][cell.c] = kind }
        (pieces, piece, isDirty) = (pieces + 1, [], true)
        let full = cells.indices.filter { !cells[$0].contains(-1) }
        if full.isEmpty { return spawn() }
        lit = (full, time + style.flash)
    }

    private func clears() {
        guard let rows = lit?.rows else { return }
        cells = Array(repeating: Array(repeating: -1, count: columns), count: rows.count) + cells.indices.filter { !rows.contains($0) }.map { cells[$0] }
        (lines, lit) = (lines + rows.count, nil)
        if lines >= goal { (isOver, isDirty) = (true, true) } else { spawn() }
    }

    private var again = Double.infinity, trail: (cells: [(r: Int, c: Int)], begin: Double) = ([], 0)

    func press(_ chord: KeyChord, held seconds: Double) throws {
        if style.asksForKeys, seconds < 1.0 / 60 { pressed += 1; return }
        try press(chord)
        advance(to: time + seconds)
        if seconds >= 1.0 / 60 { again = .infinity }
    }

    func press(_ chord: KeyChord) throws {
        pressed += 1
        advance(to: time + 0.001)
        guard !isOver, !piece.isEmpty, let deed = style.keys.first(where: { KeyChord(parsing: $0.value) == chord })?.key else { return }
        if style.loses > 0, dice.roll(style.loses) == 0 { return }
        switch deed {
        case "left": move(0, -1)
        case "right": move(0, 1)
        case "turn": turn()
        default:
            if style.isSoft { if !move(1, 0) { lies() } } else { drops() }
            if style.sticks { again = time + 0.2 }
        }
    }

    private func drops() {
        var cells: [(r: Int, c: Int)] = []
        repeat { cells += piece } while move(1, 0)
        let place = piece
        lies()
        if style.hasTrail { trail = (cells.filter { cell in !place.contains { $0.r == cell.r && $0.c == cell.c } }, time) }
    }

    // MARK: - Time

    func now() -> Double { time }
    func sleep(until moment: Double) { advance(to: moment) }

    func advance(to moment: Double) {
        while time < moment {
            time = [moment, Double(frame + 1) / 60, coming.first?.at ?? .infinity].filter { $0 > time }.min() ?? moment
            if let lit, lit.until <= time { clears() }
            if again <= time { again = .infinity; if !piece.isEmpty, !isOver { drops() } }
            if !isOver, !piece.isEmpty, due <= time {
                due += rowTime
                if !move(1, 0) { lies() }
            }
            if time >= Double(frame + 1) / 60 { draw() }
            while let first = coming.first, first.at <= time { (newest, _) = (first.picture, coming.removeFirst()) }
        }
    }

    func next(after serial: Int, until moment: Double) -> ColorPicture? {
        while true {
            if let newest, newest.serial > serial { return newest }
            guard time < moment else { return nil }
            advance(to: min(moment, time + 1.0 / 120))
        }
    }

    // MARK: - What it looks like

    private func draw() {
        frame += 1
        guard isDirty || lit != nil || time < trail.begin + 0.5 else { return }
        (isDirty, serial) = (false, serial + 1)
        coming.append((ColorPicture(frame: area, at: time, serial: serial) { [self] in paint($0) }, time + 0.015))
    }

    private func paint(_ bytes: UnsafeMutablePointer<UInt8>) {
        guard let context = ColorPicture.context(bytes, area.width, area.height, stride: area.width * 4) else { return }
        context.translateBy(x: 0, y: CGFloat(area.height))
        context.scaleBy(x: 1, y: -1)
        fill(context, CGRect(x: 0, y: 0, width: area.width, height: area.height), PixelColor(red: 90, green: 92, blue: 98))
        for r in 0..<rows { for c in 0..<columns {
            fill(context, box(r, c), style.line ?? style.ground)
            fill(context, box(r, c).insetBy(dx: style.line == nil ? 0 : 1, dy: style.line == nil ? 0 : 1), (r + c) % 2 == 0 ? style.ground : style.other ?? style.ground)
            if cells[r][c] >= 0 { block(context, box(r, c), style.colors[cells[r][c] % style.colors.count]) }
            if let lit, lit.rows.contains(r) { fill(context, box(r, c), Int(time * 20) % 2 == 0 ? PixelColor(red: 255, green: 255, blue: 255) : PixelColor(red: 190, green: 190, blue: 190)) }
        } }
        for cell in trail.cells where time < trail.begin + 0.4 { fill(context, box(cell.r, cell.c), PixelColor(red: 200, green: 200, blue: 200), 0.5 * (1 - (time - trail.begin) / 0.4)) }
        let color = style.colors[kind % style.colors.count]
        var down = 0
        while !piece.isEmpty, fits(piece.map { ($0.r + down + 1, $0.c) }) { down += 1 }
        for cell in piece where style.ghost != .none && cell.r + down >= 0 {
            let place = box(cell.r + down, cell.c).insetBy(dx: 1, dy: 1)
            if style.ghost == .gray { block(context, place, PixelColor(red: 200, green: 200, blue: 200)) } else if style.ghost == .pale { fill(context, place, color, 0.3) } else { context.setStrokeColor(cg(color, 1)); context.stroke(place.insetBy(dx: 1, dy: 1), width: 2) }
        }
        for cell in piece where cell.r >= 0 { block(context, box(cell.r, cell.c), color) }
        guard style.showsNext else { return }
        fill(context, CGRect(x: 400, y: 60, width: 140, height: 100), style.ground)
        for (r, row) in style.shapes[following].enumerated() { for (c, sign) in row.enumerated() where sign == "#" { block(context, CGRect(x: 420 + c * 22, y: 80 + r * 22, width: 22, height: 22), style.colors[following % style.colors.count]) } }
    }

    private func box(_ r: Int, _ c: Int) -> CGRect { CGRect(x: 60 + c * style.cell, y: 40 + r * style.cell, width: style.cell, height: style.cell) }
    private func cg(_ color: PixelColor, _ alpha: Double) -> CGColor { CGColor(srgbRed: Double(color.red) / 255, green: Double(color.green) / 255, blue: Double(color.blue) / 255, alpha: alpha) }
    private func fill(_ context: CGContext, _ box: CGRect, _ color: PixelColor, _ alpha: Double = 1) { context.setFillColor(cg(color, alpha)); context.fill(box) }
    private func block(_ context: CGContext, _ box: CGRect, _ color: PixelColor) {
        fill(context, box.insetBy(dx: 1, dy: 1), color)
        fill(context, CGRect(x: box.minX + 1, y: box.minY + 1, width: box.width - 2, height: 4), PixelColor(red: 255, green: 255, blue: 255), 0.4)
    }

    // MARK: - The rest of the world

    func onPicture(_ hear: @escaping @Sendable (ColorPicture) -> Void) {}
    func lines(_ picture: ColorPicture, in area: PixelRect) -> [SeenWords] { [] }
    func numbers(_ picture: ColorPicture, in area: PixelRect) -> [SeenWords] { [SeenWords("\(lines)", area)] }
    func cells(_ picture: ColorPicture, _ boxes: [PixelRect]) -> [String?] { boxes.map { _ in nil } }
    func mayPress(_ text: String) throws {}
    func click(_ x: Int, _ y: Int) throws {}
    func type(_ letters: String) throws { if let chord = KeyChord(parsing: letters) { try press(chord) } }

    func run(_ script: String, _ code: String, seconds: Double = 3_000, shelf: any SolverKeeping = NoShelf()) -> (end: ReflexEnd, finding: String?) {
        let parts = ReflexParts(clock: self, eyes: self, reader: self, others: NoSecondEyes(), hands: self, isAllowed: { [unowned self] in try isAllowed() }), bench = SolverBench(shelf)
        if !code.isEmpty { bench.tryOut(SolverText(name: "falling", code: code)) }
        guard let reflex = Reflex(parts, area: area, given: newest, words: [], seconds: seconds),
              let program = ReflexScript(reflex, desk: SolverDesk(bench: bench, engines: NoEngines(), reader: self, unfair: { FairPlay.refusal($0, words: []) })) else { return (.stopped, nil) }
        return (program.run(script) { false }, reflex.finding)
    }
}
