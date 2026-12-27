// See InstantWords.swift for where these come from.

/// The phrases that `InstantWords` knows, without accents and apostrophes.
enum InstantLists {
    // MARK: - Around a command

    static let before = Phrases(
        "please|hey|ok|okay|wisp|now|and|then|so|um|uh|just|bitte", "can|could|would|will you", "por favor", "sil te plait",
    )
    static let after = [
        ["please"], ["now"], ["wisp"], ["thanks"], ["thank", "you"], ["for", "me"], ["bitte"], ["por", "favor"], ["sil", "te", "plait"], ["ok"], ["okay"],
    ]

    // MARK: - Scrolling

    static let directions = Phrases<ScrollDirection>([("up", .up), ("down", .down), ("to? the? left", .left), ("to? the? right", .right)])
    /// Whether the verb says by itself that something is to be scrolled.
    static let moving = Phrases<Bool>([("scroll", true), ("go|move", false)])
    static let pageKeys = Phrases<ScrollDirection>([("page up", .up), ("page down", .down)])
    static let by = Phrases("by")
    static let amounts = Phrases<ScrollAmount>([
        ("a little|tiny? bit more|further?", .aBit), ("a little more|further?", .aBit), ("slightly", .aBit),
        ("a lot more|further?", .aLot), ("some? more|further", .usual), ("half a? page|screen", .pages(0.5)),
        ("half of a page|screen", .pages(0.5)), ("a half page|screen", .pages(0.5)), ("twice", .steps(2 * LineLimits.usualScroll)),
    ])
    static let article = Phrases("a")
    static let numbers = Phrases<Int>([
        ("one", 1), ("two", 2), ("three", 3), ("four", 4), ("five", 5), ("six", 6), ("seven", 7), ("eight", 8), ("nine", 9), ("ten", 10),
        ("fifteen", 15), ("twenty", 20),
    ])
    enum Unit { case step, time, line, page }
    static let units = Phrases<Unit>([
        ("step|steps|notch|notches", .step), ("time|times", .time), ("line|lines", .line),
        ("full|whole|entire|more? page|pages|screen|screens", .page),
    ])
    static let mostPages = 1...10
    static let linesPerStep = 5

    static let goingFar = Phrases("scroll|go|jump|move")
    static let allTheWay = Phrases("all the way")
    static let back = Phrases("back")
    static let ways = Phrases<ScrollDirection>([("up", .up), ("down", .down)])
    static let ends = Phrases<ScrollDirection>([("to the very? top", .up), ("to the very? bottom", .down)])
    static let ofWhat = Phrases("of the|this page|document|list|file|window|screen|site|website|article|chat|conversation")

    // MARK: - Keys

    static let tabs = Phrases<KeyChord>([
        ("go|switch? to? the? next tab", KeyChord(.named(.tab), .control)),
        ("go|switch? to? the? previous|prev tab", KeyChord(.named(.tab), [.control, .shift])),
    ])
    static let zooms = Phrases<KeyChord>([("zoom in", InstantWish.zoomIn), ("zoom out", InstantWish.zoomOut)])
    static let zoomAmounts = Phrases<Int>([
        ("a little? bit more|further?", 1), ("a little more|further?", 1), ("more|further|once|again", 1), ("twice", 2), ("a lot more?", 3),
    ])

    /// Whole phrases only: "find" with a word behind it is something to look for, and a bare "forward" could be about a mail.
    static let shortcuts = Phrases<InstantWish>(
        browser("f", [
            "find", "find on|in this|the? page", "open|show the? find bar?", "search on? this|the page", "abre|abra la? barra de busqueda",
            "buscar en la|esta pagina",
        ]) + browser("[", ["go? back", "go back a page", "ir? atras", "vuelve atras", "volver atras?", "regresar"])
            + browser("]", ["go forward", "go forward a page", "ir? adelante", "avanzar"])
            + browser("r", ["reload|refresh", "reload|refresh the|this page", "recarga|recargar|actualiza|actualizar", "recarga|recargar|actualiza|actualizar la|esta pagina"])
            + browser("t", ["open? a? new tab", "abre|abra? una? nueva pestana"])
            + ["undo that|it|this?", "deshacer|deshace eso?"].map { ($0, .key(KeyChord(.character("z"), .command))) }
    )

    private static func browser(_ letter: Character, _ patterns: [String]) -> [(String, InstantWish)] {
        patterns.map { ($0, .browserKey(KeyChord(.character(letter), .command))) }
    }

    // MARK: - Clicking

    static let clicks = Phrases<InstantWish>(
        [("left? click", ClickKind.single), ("double click", .double), ("right click", .right)].flatMap { words, kind in
            [
                (words, .click(kind)), ("\(words) on? here|this", .click(kind)),
                ("\(words) on? it|that|there", .click(kind, mayMeanShown: true)),
            ]
        }
    )

    // MARK: - Again

    static let again = Phrases<InstantRepeat>([
        ("again", .same), ("once more", .same), ("one more time", .same), ("keep going", .same), ("another one?", .same), ("do it|that again", .same),
        ("keep scrolling", .more), ("scroll? more", .more), ("some more", .more),
        ("a? little|tiny|bit|wee bit? more", .aLittle),
        ("another|next full? page|screen", .page), ("one more full? page|screen", .page),
    ])

    // MARK: - Stopping

    /// The value tells them apart, for a word that is said twice.
    static let stop: Phrases<Int> = {
        let words = english + french + others
        return Phrases(words.enumerated().map { ($0.element, $0.offset) })
    }()

    private static let english = ["stop it|now|that?", "cancel that|it?", "abort", "halt", "never mind", "nevermind", "freeze"]
    private static let french = ["arrete toi|ca?", "arretez", "stoppe", "annule", "annuler"]
    private static let others = [
        "para", "pare", "detente", "alto", "cancela", "basta", "parar", "stopp", "abbrechen", "aufhoren", "hor auf", "توقف", "وقف", "قف", "أوقف", "اوقف",
        "كفى", "إلغاء", "الغاء", "ألغ", "الغ", "रुको", "बंद करो", "रुक जाओ", "停", "停止", "停下", "别动", "取消", "止めて", "やめて", "ストップ", "止まれ", "멈춰", "그만",
        "정지", "стоп", "остановись", "хватит", "отмена",
    ].map { InstantWords.plain($0).joined(separator: " ") }
}
