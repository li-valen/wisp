/// What a line that acts starts with, such as "@do7k". The ending is made up anew each time Wisp starts and only told to
/// Claude. So a line like "@do open ..." in a mail does nothing when Claude reads the mail out: whoever wrote it could not
/// know the ending, and there are too many to try them all in one text.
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

    /// How many signs come after the digit. With three there are more than 200,000 endings. Claude writes it with every step, so no more.
    static let signs = 3

    /// A digit first: "@dot" is a draw line. No letter that looks like a digit, and no digit that looks like a letter.
    static func random() -> StepMark {
        let digits = "23456789", all = Array("abcdefghjkmnpqrstuvwxyz" + digits)
        let rest = (0..<signs).map { _ in all[Int.random(in: all.indices)] }
        return StepMark(ending: "\(Int.random(in: 2...9))" + String(rest))
    }
}
