import CoreGraphics
import LiveWatchCore
import WispHandsCore

// What a reflex needs of the world. The real parts are in ReflexMac, and the tests have a made-up game with a clock of its own.

/// Seconds that only go forward. The pictures say by the same clock when they were shown.
public protocol ReflexClock: Sendable {
    func now() -> Double
    func sleep(until moment: Double)
}

/// The live pictures of the area. Blocks whoever waits: a program has a thread of its own.
public protocol ReflexEyes: Sendable {
    var newest: ColorPicture? { get }
    /// The newest picture once there is one after that number, or nil when there was none by then.
    func next(after serial: Int, until moment: Double) -> ColorPicture?
    /// Hears of every picture as it comes, also of those that the program is too busy to look at.
    func onPicture(_ hear: @escaping @Sendable (ColorPicture) -> Void)
}

/// A text that stands somewhere, in pixels of Claude's picture.
public struct SeenWords: Equatable, Sendable {
    public let text: String
    public let box: PixelRect
    /// Whether it is known to be something to press.
    public let isButton: Bool

    public init(_ text: String, _ box: PixelRect, isButton: Bool = false) { (self.text, self.box, self.isButton) = (text, box, isButton) }

    /// The whole number that it is, and nothing else.
    var number: Int? {
        let digits = text.filter { !$0.isWhitespace }
        guard !digits.isEmpty, digits.count <= 9, digits.utf8.allSatisfy({ (48...57).contains($0) }) else { return nil }
        return Int(digits)
    }
}

/// Reads a picture.
public protocol PictureReading: Sendable {
    func lines(_ picture: ColorPicture, in area: PixelRect) -> [SeenWords]
    func numbers(_ picture: ColorPicture, in area: PixelRect) -> [SeenWords]
    /// What is written in each of these cells: "" for nothing at all, and nil if there is something that cannot be read.
    func cells(_ picture: ColorPicture, _ boxes: [PixelRect]) -> [String?]
}

/// Words and places from somewhere else than the picture: the page itself, or the list of controls. Asked beside the program, which goes on meanwhile.
public protocol SecondEyes: Sendable {
    /// Asks now, and returns at once.
    func ask() -> Int
    /// Nil if the answer was not there by then.
    func answer(to ticket: Int, until moment: Double) -> SecondSight?
}

public struct SecondSight: Sendable {
    /// Nil if it cannot say what is there, as for a canvas.
    public let words: [SeenWords]?
    /// From the question to the answer.
    public let seconds: Double

    public init(words: [SeenWords]?, seconds: Double) { (self.words, self.seconds) = (words, seconds) }
}

public struct NoSecondEyes: SecondEyes {
    public init() {}
    public func ask() -> Int { 0 }
    public func answer(to ticket: Int, until moment: Double) -> SecondSight? { SecondSight(words: nil, seconds: 0) }
}

/// Clicks and keys, by pixels of Claude's picture. Everything throws `Over` once it must not go on.
protocol ReflexActing {
    /// What stands on something that is about to be clicked because of that.
    func mayPress(_ text: String) throws
    /// These will be clicked right after each other.
    func getReady(for burst: [PixelRect])
    func click(_ x: Int, _ y: Int) throws
    /// Presses at the one place and lets go at the other.
    func drag(_ from: (x: Int, y: Int), _ to: (x: Int, y: Int)) throws
    /// The pointer goes there, and nothing is pressed.
    func hover(_ x: Int, _ y: Int) throws
    func press(_ chord: KeyChord) throws
    /// The same, but the key stays down for so many seconds. A game that looks at the keys once a frame would miss that it went up.
    func press(_ chord: KeyChord, held seconds: Double) throws
    func type(_ letters: String) throws
}

extension ReflexActing {
    func getReady(for burst: [PixelRect]) {}
    func drag(_ from: (x: Int, y: Int), _ to: (x: Int, y: Int)) throws {}
    func hover(_ x: Int, _ y: Int) throws {}
    func press(_ chord: KeyChord, held seconds: Double) throws { try press(chord) }
}

/// The program is over. Thrown through the script, whatever it catches.
struct Over: Error, Equatable {
    let end: ReflexEnd
}
