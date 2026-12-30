import WispCore

/// Whether a solver may help here. Against another person in a live game it may not: that is unfair, and sites close accounts for it. Claude says against whom it is,
/// and what stands on the screen has to agree. Pure.
public enum FairPlay {
    public enum Opponent: String, Sendable { case nobody, chance, computer, person }

    /// - Parameters:
    ///   - said: What Claude has written. Without a word of it there is no help.
    ///   - words: Everything that is written in the window, its title included.
    public static func refusal(_ said: String?, words: [String]) -> ReflexRefusal? {
        guard let said, let opponent = Opponent(rawValue: said.lowercased()), opponent != .person else { return .livePerson }
        let texts = words.map { AskedWords.plain($0) }
        let isLive = texts.contains(where: live.matches), isHarmless = texts.contains(where: harmless.matches)
        return isLive && !isHarmless ? .livePerson : nil
    }

    /// What only a game against somebody else has.
    private static let live = WordPattern("""
    \\b(?:offer (?:a )?draw|rated|ranked|casual game|(?:rapid|blitz|bullet|classical) (?:rated|casual)|your opponent|opponent (?:is|has|left|disconnected)|waiting for (?:your )?opponent|abort game|\
    claim victory|gewertet|remis anbieten|dein gegner|proposer (?:la )?nulle|partie classee|ofrecer tablas|por puntos)\\b
    """)
    /// Over, alone, or against a machine.
    private static let harmless = WordPattern("""
    \\b(?:computer|bots?|stockfish|ai|cpu|engine|vs ?(?:computer|bot|ai|cpu)|practice|training|trainer|puzzles?|analysis|analyse|analyze|study|lesson|game over|rematch|new game|review|checkmate|\
    you (?:won|lost|win|lose)|ubung|analyse|partie beendet|ordinateur|entrainement|ordenador|computadora|ejercicio)\\b
    """)
}
