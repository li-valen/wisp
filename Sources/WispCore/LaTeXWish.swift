/// What someone wants who asks for LaTeX.
public struct LaTeXWish: Equatable, Sendable {
    public enum Place: Equatable, Sendable {
        /// What Wisp drew, just as it is.
        case board
        /// Something that is visible on a screen, or that only Claude can pick out.
        case screen
    }

    /// The two forms that math on a board has.
    public enum Kind: Equatable, Sendable { case lines, diagram }

    public let place: Place
    /// What it was called, the likeliest first. Empty when the words fit any board.
    public let kinds: [Kind]
    /// All boards that fit, as in "copy both boards".
    public let isAll: Bool
    /// "This", "that" or "here", and no other place: it is where the pointer is.
    public let isPointedAt: Bool
    /// One formula, while a board can have several.
    public let isOneFormula: Bool
    /// False for a copy without the short reasons beside the lines.
    public let hasReasons: Bool
    /// "Give me the proof in LaTeX" means the one on the board. When there is none, it still has to be written.
    public let mayBeNew: Bool

    public init(
        _ place: Place, kinds: [Kind] = [], isAll: Bool = false, isPointedAt: Bool = false, isOneFormula: Bool = false,
        hasReasons: Bool = true, mayBeNew: Bool = false
    ) {
        (self.place, self.kinds, self.isAll, self.isPointedAt) = (place, kinds, isAll, isPointedAt)
        (self.isOneFormula, self.hasReasons, self.mayBeNew) = (isOneFormula, hasReasons, mayBeNew)
    }
}
