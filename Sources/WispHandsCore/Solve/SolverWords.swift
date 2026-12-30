import WispCore

/// Whether what the person says may be about a game or puzzle with rules: to play it, to solve it, or to ask what to do in it. Only then Claude hears of solvers.
/// Wide on purpose, like `ReflexWords`: too often costs some 900 tokens and nothing else.
public enum SolverWords {
    /// - Parameter words: The person's own, without anything that Wisp puts in front of them.
    public static func mayNeed(_ words: String) -> Bool {
        let plain = AskedWords.plain(words)
        return anywhere.matches(plain) && !elsewhere.matches(plain) && ReadyWay(for: words) == nil && (coaching.matches(plain) || !GuideWords.mayBeGuide(words))
    }

    /// Whether the title of a window names a game with rules, such as "Play Chess Online Against the Computer". Nobody has to say it once it is there.
    public static func isGame(_ title: String) -> Bool { title.contains { !$0.isWhitespace } && titles.matches(AskedWords.plain(title)) }

    private static let titles = WordPattern("\\b(?:sudoku|chess|checkers|draughts|crossword|nonograms?|picross|minesweeper|wordle|2048|connect (?:four|4)|tetris|reversi|othello|gomoku|tic tac toe|puzzles?|schach|ratsel|echecs|ajedrez)\\b|象棋|数独")

    /// Sounds like somebody who wants to be shown the way through an app, and may be about a board all the same. Claude sees which.
    private static let coaching = WordPattern("\\bwhat (?:should|do|would|can) (?:i|you|we) (?:do|play|move)\\b")

    private static let anywhere = WordPattern("\\b(?:\(english)|\(others))\\b|玩|下棋|象棋|数独|解(?:开|出|这)|谜")

    private static let english = """
    play|playing|games?|puzzles?|solve|solver|solution|sudoku|chess|checkers|boards?|grid|crossword|nonogram|minesweeper|wordle|tetris|beat|defeat|outplay|win|winning|stockfish|bots?|opponent|\
    (?:best|next|good|better|bad|my|this|that) moves?|moves? (?:here|now|next)|whose move|mate in|check ?mate|blunder|opening|endgame|\
    what (?:should|do|would|can) (?:i|you|we) (?:do|play|move)(?: (?:here|now|next|against|in))?|why (?:is|was) (?:that|this|it) (?:so )?(?:bad|good|wrong|a mistake|a blunder)|finish (?:it|this|the) (?:for me|puzzle|game|level|board)
    """
    private static let others = """
    spiel(?:e|en|st)?|schach|ratsel|lose|losen|zug|was soll ich (?:hier )?(?:tun|machen|spielen|ziehen)|joue(?:r|z)?|jeu|echecs|resou(?:s|dre)|coup|que dois je (?:faire|jouer)|\
    juega|jugar|juego|ajedrez|resuelve|resolver|jugada|que (?:hago|juego) aqui
    """
    /// The same words, about something else.
    private static let elsewhere = WordPattern("\\b(?:play (?:some |the |a |my |this )?(?:music|song|songs|playlist|album|video|podcast|radio|movie|episode|next song)|(?:next|last) (?:song|track)|opening (?:hours|times))\\b")
}
