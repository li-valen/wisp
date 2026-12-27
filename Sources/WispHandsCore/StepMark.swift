/// What a line that acts starts with, such as "@do7k". The ending is made up anew each time Wisp starts and only told to
/// Claude. So a line like "@do open ..." in a mail does nothing when Claude reads the mail out: whoever wrote it could not
/// know the ending.
public struct StepMark: Equatable, Sendable {
    static let start = "@do"
    /// Without an ending. For tests only.
    public static let plain = StepMark(ending: "")
    /// The same for every question, because the process that is started ahead of time has it in its instructions.
    public static let ofThisLaunch = StepMark.random()

    public let text: String

    public init(ending: String) {
        text = Self.start + ending
    }

    /// A digit first: "@dot" is a draw line. Short, because Claude writes it with every step. No letter that looks like a digit.
    static func random() -> StepMark {
        let letters = "abcdefghjkmnpqrstuvwxyz"
        return StepMark(ending: "\(Int.random(in: 2...9))\(letters.randomElement() ?? "k")")
    }
}
