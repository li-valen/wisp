/// One thing to do on the Mac. Each case is named after the verb of its "@do" line.
public enum HandCommand: Equatable, Sendable {
    case click(HandTarget, ClickKind = .single)
    /// Types into `into`, or into whatever has the focus. A line break in the text is a press of Return.
    case type(text: String, into: HandTarget? = nil)
    case key(KeyChord, times: Int = 1)
    /// An app, a web or mail address, or a folder, as Claude wrote it.
    case open(String)
    /// Without a target it scrolls the middle of the front window.
    case scroll(ScrollDirection, steps: Int = LineLimits.usualScroll, at: HandTarget? = nil)
    case drag(from: HandTarget, to: HandTarget)
    /// Nil waits until the screen is quiet.
    case wait(seconds: Double? = nil)
    /// The titles from the menu bar down, such as ["File", "Save"]. Never empty.
    case menu([String])
    case focus(app: String)
    /// The task is finished. The text is one sentence to say, or empty if all of it was said before.
    case done(String)
}

public enum ClickKind: String, CaseIterable, Sendable {
    case single, double, right
}

public enum ScrollDirection: String, CaseIterable, Sendable {
    case up, down, left, right
}

/// Where a command acts.
public enum HandTarget: Equatable, Sendable {
    /// From the element list. Exact, and still right when the element has moved since.
    case element(ElementID)
    case pixel(PicturePixel)
    /// Something that Claude has not seen, by what it is called there. `StepRunner.withNumber` finds the element once it is there.
    case named(String)
}

/// The number of a listed element, written e12. During one task a number is never given to a second element.
public struct ElementID: Hashable, Sendable, CustomStringConvertible {
    public let number: Int

    public init(_ number: Int) {
        self.number = number
    }

    /// Reads "e12". Nil for anything else, "e0" and "e-1" included.
    public init?(parsing text: String) {
        let digits = text.dropFirst()
        guard text.first == "e", digits.utf8.allSatisfy((UInt8(ascii: "0")...UInt8(ascii: "9")).contains),
              let number = Int(digits), number > 0 else { return nil }
        self.number = number
    }

    public var description: String { "e\(number)" }
}

/// A pixel of the picture of one screen, counted from its top left corner. Screens count from 1.
public struct PicturePixel: Equatable, Sendable {
    public let x: Double
    public let y: Double
    public let screen: Int

    public init(x: Double, y: Double, screen: Int = 1) {
        self.x = x
        self.y = y
        self.screen = screen
    }
}

/// One "@do" line, read.
public struct HandStep: Equatable, Sendable {
    public let command: HandCommand
    /// What Claude says the step does, from the word at the end of the line. `RiskJudge` looks for itself as well.
    public let risk: Risk?
    /// Claude says that it does none of these: the word "safe" at the end. It only counts for things that say nothing about themselves.
    public let isSafe: Bool

    public init(_ command: HandCommand, risk: Risk? = nil, isSafe: Bool = false) {
        self.command = command
        self.risk = risk
        self.isSafe = isSafe
    }
}

/// One part of a reply, in the order it arrived.
public enum HandsPiece: Equatable, Sendable {
    /// Everything that is not an "@do" line, unchanged: words to speak and the canvas's draw lines. Never empty.
    case text(String)
    case step(HandStep)
    /// Claude wants to read the page in front. Whatever follows in the reply does not count.
    case read(PageWish)
    /// A program that Wisp carries out by itself, against live pictures.
    case reflex(ReflexOrder)
    /// A solver to try out beside everything else, for a program that comes later.
    case solver(SolverOrder)
    /// An "@do" line that makes no sense. Never spoken. Claude is told, and the steps after it do not run.
    case unreadable
}

/// Limits on what one "@do" line may hold. A line outside them is `HandsPiece.unreadable`. Only a count or a wait that is too large is
/// taken for the largest one: it is clear what was meant, and refusing it would lose the rest of the reply as well.
public enum LineLimits {
    public static let bytes = 16_384
    public static let typedCharacters = 4_000
    public static let nameCharacters = 200
    public static let urlCharacters = 2_000
    public static let menuDepth = 6
    public static let keyRepeats = 1...50
    public static let scrollSteps = 1...50
    public static let usualScroll = 5
    public static let waitSeconds = 0.0...10.0
    public static let screens = 1...16
    /// Ends the line of a step that sends, deletes, pays and hands in nothing.
    static let safe = "safe"
}
