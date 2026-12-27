/// The colors of a math board: flat blocks, and one coral thing at a time, which is what the voice is on.
public struct MathTheme: Equatable, Sendable {
    /// The board itself.
    public let paper: MathTint
    /// Formulas and the title.
    public let ink: MathTint
    /// The column of reasons.
    public let notes: MathTint
    public let noteInk: MathTint
    public let accent: MathTint
    public let onAccent: MathTint

    public init(paper: MathTint, ink: MathTint, notes: MathTint, noteInk: MathTint, accent: MathTint, onAccent: MathTint) {
        self.paper = paper
        self.ink = ink
        self.notes = notes
        self.noteInk = noteInk
        self.accent = accent
        self.onAccent = onAccent
    }

    private static let cream = MathTint(0xFFF4E8), plum = MathTint(0x2A1A2E), coral = MathTint(0xFF6B4A), sage = MathTint(0x8FBF9F)

    public static let light = MathTheme(paper: cream, ink: plum, notes: sage, noteInk: plum, accent: coral, onAccent: plum)
    public static let dark = MathTheme(paper: plum, ink: cream, notes: sage, noteInk: plum, accent: coral, onAccent: plum)

    /// How solid the other lines stay while the voice is on one. Still legible, no longer loud.
    static let quietStrength = 0.66
    static let quietNoteStrength = 0.8

    var quietInk: MathTint { paper.mixed(with: ink, Self.quietStrength) }
    var quietNoteInk: MathTint { notes.mixed(with: noteInk, Self.quietNoteStrength) }
}
