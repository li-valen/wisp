// See InstantWords.swift for where these come from.

/// The phrases that `InstantWords` knows, without accents and apostrophes.
enum InstantLists {
    // MARK: - Around a command

    static let before = Phrases(
        "please|hey|ok|okay|wisp|now|and|then|so|um|uh|just|bitte", "can|could|would|will you", "por favor", "sil te plait",
    )
    static let after = [
        ["please"], ["for", "now"], ["now"], ["wisp"], ["thanks"], ["thank", "you"], ["for", "me"], ["bitte"], ["por", "favor"], ["sil", "te", "plait"],
        ["ok"], ["okay"],
    ]

    // MARK: - Scrolling

    static let directions = Phrases<ScrollDirection>([
        ("up", .up), ("down", .down), ("left", .left), ("to the? left", .left), ("right", .right), ("to the? right", .right),
    ])
    enum Verb { case scroll, jump, go }
    static let verbs = Phrases<Verb>([("scroll", .scroll), ("scroll the|this page|document|window|screen", .scroll), ("jump", .jump), ("go|move", .go)])
    static let pageKeys = Phrases<ScrollDirection>([("page up", .up), ("page down", .down)])
    static let back = Phrases("back")
    static let just = Phrases("just"), by = Phrases("by")
    static let amounts = Phrases<ScrollAmount>([
        ("a little|tiny? bit more|further?", .aBit), ("a little more|further?", .aBit), ("slightly", .aBit), ("a few lines|steps", .aBit),
        ("a lot more|further?", .aLot), ("some? more|further", .usual), ("half a? page|screen", .pages(0.5)),
        ("half of a page|screen", .pages(0.5)), ("a half page|screen", .pages(0.5)), ("a couple of? pages|screens", .pages(2)),
        ("twice", .steps(2 * LineLimits.usualScroll)),
    ])
    static let article = Phrases("a", "another")
    static let numbers = Phrases<Int>([
        ("one", 1), ("two", 2), ("three", 3), ("four", 4), ("five", 5), ("six", 6), ("seven", 7), ("eight", 8), ("nine", 9), ("ten", 10),
        ("fifteen", 15), ("twenty", 20),
    ])
    enum Unit { case step, time, line, page }
    static let units = Phrases<Unit>([
        ("step|steps|notch|notches", .step), ("time|times", .time), ("line|lines", .line),
        ("full|whole|entire|more? page|pages|screen|screens", .page),
    ])
    static let mostTimes = 1...10
    static let linesPerStep = 5

    static let allTheWay = Phrases("all the way")
    static let ends = Phrases<ScrollDirection>([("to the? very? top", .up), ("to the? very? bottom", .down)])
    /// Whoever talks with Claude can also "go back to the beginning" of what was explained. So these need "scroll" or "of the page".
    static let vagueEnds = Phrases<ScrollDirection>([("to the? very? beginning|start", .up), ("to the? very? end", .down)])
    static let ofWhat = Phrases("of the|this? page|document|list|file|window|screen|site|website|article|chat|conversation")

    // MARK: - Keys

    static let tabs = Phrases<KeyChord>([
        ("go|switch? to? the? next tab", InstantWish.nextTab),
        ("go|switch? to? the? previous|prev tab", InstantWish.previousTab),
    ])
    static let zooms = Phrases<KeyChord>([("zoom in", InstantWish.zoomIn), ("zoom out", InstantWish.zoomOut)])
    static let zoomAmounts = Phrases<Int>([
        ("a little? bit more|further?", 1), ("a little more|further?", 1), ("more|further", 1), ("a lot more?", 3),
    ])
    static let onceMore = Phrases("again", "once more|again?", "one more time"), twice = Phrases("twice")

    /// Whole phrases only: "find" with a word behind it is something to look for, and a bare "forward" could be about a mail, except right after "back".
    static let shortcuts = Phrases<InstantWish>(
        browser("f", [
            "find", "find on|in this|the? page", "open|show the? find bar?", "search on? this|the page", "abre|abra la? barra de busqueda",
            "buscar en la|esta pagina",
        ]) + browser("[", ["go? back again?", "go? back a|one page", "ir? atras", "vuelve atras", "volver atras?", "regresar"])
            + browser("]", ["go forward again?", "go forward a|one page", "ir? adelante", "avanzar"])
            + browser("r", ["reload|refresh again?", "reload|refresh the|this page", "recarga|recargar|actualiza|actualizar", "recarga|recargar|actualiza|actualizar la|esta pagina"])
            + browser("t", ["open? a? new tab", "abre|abra? una? nueva pestana"])
            + ["undo that|it|this? again?", "deshacer|deshace eso?"].map { ($0, .key(InstantWish.undo)) }
            + [("forward again?", .again(.forward))]
    )

    private static func browser(_ letter: Character, _ patterns: [String]) -> [(String, InstantWish)] {
        patterns.map { ($0, .browserKey(KeyChord(.character(letter), .command))) }
    }

    // MARK: - Clicking

    static let clicks = Phrases<InstantWish>(
        [("left? click", ClickKind.single), ("double click", .double), ("right click", .right)].flatMap { words, kind in
            [
                ("\(words) again?", .click(kind)), ("\(words) on? here|this", .click(kind)),
                ("\(words) on? it|that|there", .click(kind, mayMeanShown: true)),
            ]
        }
    )

    // MARK: - Again

    static let again = Phrases<InstantRepeat>([
        ("again", .same), ("once more|again", .same), ("one more time", .same), ("keep going", .same), ("another one?", .same), ("do it|that again", .same),
        ("keep scrolling", .more), ("scroll? some? more|further", .more), ("scroll again", .more),
        ("scroll? a? little|tiny|bit|wee bit? more|further", .aLittle),
        ("scroll? another|next full? page|screen", .page), ("scroll? one more full? page|screen", .page),
    ])

    // MARK: - Nothing

    /// What people say to somebody who works for them and shall go on.
    static let goingOn = Phrases(
        "hm|hmm|uhm|umm|erm|mhm|ah|oh", "yes|yeah|yep|sure|right|good|great|nice|perfect|cool|fine|alright", "all right", "thanks|danke|merci|gracias", "thank you",
        "go on|ahead", "go for it", "keep going|working", "keep at it", "continue|proceed", "carry on", "do it|that", "weiter", "mach weiter"
    )

    // MARK: - Stopping

    /// "No, stop" and "wait, stop" are said to somebody who is in the middle of something. Before other commands these mean something else.
    static let beforeStop = Phrases("no|wait|oh")
    static let stop = Phrases((english + french + others).map { ($0, true) })

    /// Those of them that mean nothing else when more words follow. "Para" is "for" as well.
    static let stopWords: Set<String> = ["stop", "stopp", "stoppe", "halt", "arrete", "arretez", "detente", "стоп"]

    private static let english = [
        "stop it|now|that?", "stop talking|speaking|reading|scrolling|writing|typing", "be? quiet", "shut up", "enough", "thats enough", "cancel that|it|this?", "abort",
        "halt", "never mind", "nevermind", "freeze",
    ]
    private static let french = ["arrete toi|ca?", "arretez", "stoppe", "annule", "annuler"]
    private static let others = [
        "para", "pare", "detente", "alto", "cancela", "basta", "parar", "stopp", "abbrechen", "aufhoren", "hor auf", "توقف", "وقف", "قف", "أوقف", "اوقف",
        "كفى", "إلغاء", "الغاء", "ألغ", "الغ", "रुको", "बंद करो", "रुक जाओ", "停", "停止", "停下", "别动", "取消", "止めて", "やめて", "ストップ", "止まれ", "멈춰", "그만",
        "정지", "стоп", "остановись", "хватит", "отмена",
    ].map { InstantWords.plain($0).joined(separator: " ") }
}
