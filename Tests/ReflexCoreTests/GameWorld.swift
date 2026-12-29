import LiveWatchCore
import WispHandsCore
import XCTest
@testable import ReflexCore

/// One thing on a made-up page.
struct Shape: Equatable {
    var box: PixelRect
    var color: PixelColor
    var text = ""
    var isButton = false
    /// Not in the page's own words, as on a canvas.
    var isPainted = false
}

extension PixelColor {
    static let white = PixelColor(red: 255, green: 255, blue: 255), black = PixelColor(red: 0, green: 0, blue: 0)
    static let ground = PixelColor(red: 43, green: 135, blue: 209), tile = PixelColor(red: 37, green: 109, blue: 168)
    static let scarlet = PixelColor(red: 206, green: 38, blue: 54), leaf = PixelColor(red: 75, green: 219, blue: 106)
    static let sky = PixelColor(red: 120, green: 150, blue: 190)
    static let yellow = PixelColor(red: 255, green: 209, blue: 84)
}

/// A page that takes clicks and shows shapes.
protocol MadeUpGame {
    var ground: PixelColor { get }
    var shapes: [Shape] { get }
    mutating func pressed(_ x: Int, _ y: Int, at now: Double)
    mutating func typed(_ text: String, at now: Double)
    /// More than one click before the page has drawn the first.
    mutating func cameTooEarly()
    /// Whatever goes on by itself.
    mutating func tick(at now: Double)
}

extension MadeUpGame {
    var ground: PixelColor { .ground }
    mutating func typed(_ text: String, at now: Double) {}
    mutating func tick(at now: Double) {}
    mutating func cameTooEarly() {}
    static func button(_ text: String, _ x: Int = 350, _ y: Int = 340) -> Shape {
        Shape(box: PixelRect(x: x, y: y, width: 110, height: 44), color: .yellow, text: text, isButton: true)
    }
}

/// The page, the screen, the capture, the recognizer and the clock, all made up: a frame every 60th of a second, which a program gets 10 ms later. Nothing
/// takes any time that is not written here, so a test knows to the millisecond what comes from the program.
final class GameWorld<Game: MadeUpGame>: ReflexClock, ReflexEyes, PictureReading, SecondEyes, ReflexActing, @unchecked Sendable {
    let area = PixelRect(x: 0, y: 40, width: 800, height: 420)
    var game: Game
    private(set) var time = 0.0
    private(set) var newest: ColorPicture?
    private(set) var clicks: [(x: Int, y: Int, at: Double)] = [], keys: [String] = []
    // What the world costs, in seconds.
    var frame = 1.0 / 60, capture = 0.010, input = 0.002, numbersCost = 0.009, linesCost = 0.080
    /// A page that takes a click only when it draws the next time, and only one.
    var isLate = false
    /// Every so many pictures one comes this late, as from a capture that has just handed one over.
    var isSlow: (every: Int, by: Double)?
    /// How long the page needs to say what is on it. Nil if it says nothing.
    var trip: Double?
    /// What the page says in place of the truth.
    var lie: (([SeenWords]) -> [SeenWords])?
    private(set) var asked = 0, readings = 0
    var isAllowed: (GameWorld) throws -> Void = { _ in }
    var refuses: Set<String> = []

    private var frames = 0, serial = 0
    private var shown: [Shape]?, onScreen: [Int: [Shape]] = [:]
    private var coming: [(picture: ColorPicture, at: Double)] = [], sent: [(x: Int, y: Int, text: String?, at: Double)] = []
    private var tickets: [(at: Double, words: [SeenWords])] = []
    private var hear: (@Sendable (ColorPicture) -> Void)?

    init(_ game: Game) {
        self.game = game
        advance(to: 0.2)
    }

    // MARK: - Time

    func now() -> Double { time }
    func sleep(until moment: Double) { advance(to: moment) }

    func advance(to moment: Double) {
        while time < moment {
            let nextFrame = Double(frames + 1) * frame
            let next = ([moment, nextFrame] + coming.map(\.at) + (isLate ? [] : sent.map(\.at))).filter { $0 > time }.min() ?? moment
            time = min(next, moment)
            if !isLate { deliver(sent.filter { $0.at <= time }) }
            if time >= nextFrame { draw() }
            for (picture, _) in coming where coming.first.map({ $0.at <= time }) ?? false {
                coming.removeFirst()
                // One that was overtaken never comes.
                guard picture.serial > newest?.serial ?? 0 else { continue }
                newest = picture
                hear?(picture)
            }
        }
    }

    private func deliver(_ ready: [(x: Int, y: Int, text: String?, at: Double)]) {
        sent.removeFirst(ready.count)
        for one in ready { if let text = one.text { game.typed(text, at: one.at) } else { game.pressed(one.x, one.y, at: one.at) } }
    }

    private func draw() {
        frames += 1
        if isLate {
            let ready = sent.filter { $0.at <= time }
            sent.removeFirst(ready.count)
            if let first = ready.first { game.pressed(first.x, first.y, at: time) }
            if ready.count > 1 { game.cameTooEarly() }
        }
        game.tick(at: time)
        guard game.shapes != shown else { return }
        shown = game.shapes
        serial += 1
        onScreen[serial] = game.shapes
        coming.append((Painter.picture(game.shapes, on: game.ground, area, at: time, serial: serial), time + capture + (isSlow.map { serial % $0.every == 0 ? $0.by : 0 } ?? 0)))
        coming.sort { $0.at < $1.at }
    }

    // MARK: - Eyes

    func next(after serial: Int, until moment: Double) -> ColorPicture? {
        while true {
            if let newest, newest.serial > serial { return newest }
            guard time < moment else { return nil }
            advance(to: min(moment, coming.map(\.at).filter { $0 > time }.min() ?? Double(frames + 1) * frame))
        }
    }

    func onPicture(_ hear: @escaping @Sendable (ColorPicture) -> Void) { self.hear = hear }

    private func seen(_ picture: ColorPicture, _ area: PixelRect) -> [SeenWords] {
        (onScreen[picture.serial] ?? []).filter { !$0.text.isEmpty && area.containsMiddle(of: $0.box) }.map { SeenWords($0.text, Painter.ink(in: $0.box)) }
    }

    func lines(_ picture: ColorPicture, in area: PixelRect) -> [SeenWords] {
        readings += 1
        advance(to: time + linesCost)
        return seen(picture, area)
    }

    func numbers(_ picture: ColorPicture, in area: PixelRect) -> [SeenWords] {
        advance(to: time + numbersCost)
        return seen(picture, area).filter { $0.number != nil }
    }

    func ask() -> Int {
        asked += 1
        let words = game.shapes.filter { !$0.text.isEmpty && !$0.isPainted }.map { SeenWords($0.text, $0.box, isButton: $0.isButton) }
        tickets.append((time, lie?(words) ?? words))
        return tickets.count
    }

    func answer(to ticket: Int, until moment: Double) -> SecondSight? {
        guard let trip else { return SecondSight(words: nil, seconds: 0) }
        let one = tickets[ticket - 1], ready = one.at + trip
        advance(to: min(max(ready, time), max(moment, time)))
        return ready <= time ? SecondSight(words: one.words, seconds: trip) : nil
    }

    // MARK: - Hands

    func mayPress(_ text: String) throws { if refuses.contains(text) { throw Over(end: .refused(.risky(.pay))) } }

    func click(_ x: Int, _ y: Int) throws {
        clicks.append((x, y, time))
        sent.append((x, y, nil, time + input))
    }

    func press(_ chord: KeyChord) throws { try type(chord.key == .named(.enter) ? "\n" : "\(chord.key)") }

    func type(_ letters: String) throws {
        keys.append(letters)
        sent.append((0, 0, letters, time + input))
    }

    // MARK: - Running

    @discardableResult
    func run(_ script: String, seconds: Double = 60, given: ColorPicture? = nil, file: StaticString = #filePath, line: UInt = #line) -> ReflexEnd {
        let parts = ReflexParts(clock: self, eyes: self, reader: self, others: self, hands: self, isAllowed: { [unowned self] in try isAllowed(self) })
        let words = given == nil ? newest.map { seen($0, area) } ?? [] : []
        guard let reflex = Reflex(parts, area: area, given: given ?? newest, words: words, seconds: seconds), let program = ReflexScript(reflex) else {
            XCTFail("No program", file: file, line: line)
            return .stopped
        }
        last = reflex
        let end = program.run(script) { false }
        advance(to: time + 0.1)
        return end
    }
    private(set) var last: Reflex?
}

enum Painter {
    /// Where the letters of a text are: never the whole box, as on a real tile.
    static func ink(in box: PixelRect) -> PixelRect { box.padded(by: -min(box.width, box.height) / 4) }

    static func picture(_ shapes: [Shape], on ground: PixelColor, _ area: PixelRect, at: Double, serial: Int) -> ColorPicture {
        ColorPicture(frame: area, at: at, serial: serial) { bytes in
            func fill(_ box: PixelRect, _ color: PixelColor) {
                guard let box = box.intersection(area) else { return }
                let value = UInt32(color.red) << 16 | UInt32(color.green) << 8 | UInt32(color.blue)
                bytes.withMemoryRebound(to: UInt32.self, capacity: area.area) { pixels in
                    for y in box.y..<box.maxY { (pixels + (y - area.y) * area.width + box.x - area.x).update(repeating: value, count: box.width) }
                }
            }
            fill(area, ground)
            for shape in shapes {
                fill(shape.box, shape.color)
                // Two strokes for each letter, at places that depend on it.
                let ink = ink(in: shape.box)
                for (index, letter) in shape.text.utf8.enumerated() {
                    let left = ink.x + index * 11
                    fill(PixelRect(x: left, y: ink.y + Int(letter % 7), width: 3, height: 12), shape.color.red > 128 ? .black : .white)
                    fill(PixelRect(x: left, y: ink.y + Int(letter % 5) * 3, width: 8, height: 3), shape.color.red > 128 ? .black : .white)
                }
            }
        }
    }
}

/// The same made-up chances each time.
struct Dice {
    private var state: UInt64
    init(_ seed: UInt64) { state = seed }
    mutating func roll(_ sides: Int) -> Int {
        state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
        return Int(state >> 33) % max(sides, 1)
    }
}
