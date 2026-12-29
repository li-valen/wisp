import Foundation

public extension ReadyWay {
    /// Nil for everything that Claude has to understand first.
    init?(for sentence: String) {
        guard let words = ReadyWays.core(of: sentence) else { return nil }
        for row in ReadyWays.table {
            if let way = row.pattern.parts(of: words).flatMap(row.way) {
                self = way
                return
            }
        }
        return nil
    }
}

enum ReadyWays {
    struct Row {
        let pattern: WordPattern
        /// Gets the groups of the pattern, "" for one that is not there. Nil if it is not sure after all.
        let way: ([String]) -> ReadyWay?

        init(_ pattern: String, _ way: @escaping ([String]) -> ReadyWay?) { (self.pattern, self.way) = (WordPattern("^(?i:\(pattern))$"), way) }
    }

    // MARK: - The table

    static let table: [Row] = [
        // "How long does it take me to get to Springfield", "how long does it take to Springfield", "how long to drive to the airport".
        Row("how long(?: does it take| it takes| it would take| would it take| will it take| would it be| is it)?(?: me| us)?(?: to \(go))? to (?:\(go) (?:to )?)?(.+)") { route($0[2], by: $0[0] + " " + $0[1]) },
        Row("how long(?: will| would| does)(?: the)? (?:way|trip|drive|walk|ride) to (.+?)(?: take| be)?") { route($0[0]) },
        Row("how long is the (\(trip)) to (.+)") { route($0[1], by: $0[0]) },
        Row("how far(?: away)?(?: is)?(?: it)?(?: is)?(?: to)? (.+?)(?: away)?") { route($0[0]) },
        Row("how far (?:am i|are we)(?: away)? from (.+)") { route($0[0]) },
        Row("how (?:do|can|would|should) (?:i|we) \(go) to (.+)") { route($0[1], by: $0[0]) },
        Row("(?:what is the )?(?:(?:give|show|get) me )?(?:the )?(?:directions|(?:fastest|quickest|best|shortest) (?:way|route)|way|route) to (.+)") { route($0[0]) },
        // "What's the weather in Bergen tomorrow", "how is the weather looking".
        Row("(?:what is|how is|what will|how will)? ?(?:the )?(?:weather|forecast|weather forecast)\(like)\(place)\(day)\(like)") { weather($0[0], $0[1]) },
        Row("(?:will it|is it going to|is it gonna|is it supposed to|does it look like it will) (?:rain|snow|be (?:\(kinds)))\(place)\(day)") { weather($0[0], $0[1]) },
        Row("is it (?:raining|snowing|(?:\(kinds)) out(?:side)?)\(place)\(day)") { weather($0[0], $0[1]) },
        Row("how (?:\(kinds)) is it out(?:side)?\(place)\(day)") { weather($0[0], $0[1]) },
        Row("(?:do i need|should i (?:take|bring|wear|pack)) (?:an? |my )?(?:umbrella|raincoat|jacket|coat)\(day)") { weather("", $0[0]) },
        // "Where's the nearest pharmacy", "any good Thai places near me".
        Row("(?:where is|where are|find|find me|show me|is there|are there|take me to)? ?(?:the |an? )?(?:nearest|closest) (.+?)(\(now))?(?: (?:to|from) (?:me|here))?") { near($0[0], $0[1]) },
        Row("(?:where is|where are|where can i (?:get|find|buy|eat)|is there|are there|find|find me|show me)? ?(?:an? |any |some )?(.+?)(\(now))? \(here)(\(now))?") { near($0[0], $0[1] + $0[2]) },
        // "Google the best ramen in Bergen", "look the opening hours up online".
        Row("google (.+)") { search($0[0]) },
        Row("(?:search|look) (?:the web|the internet|online|google|on google) for (.+)") { search($0[0]) },
        Row("(?:search for|look up|search) (.+) (?:online|on google|on the web|on the internet|in google)") { search($0[0]) },
        // "Find me a video about tying a tie".
        Row("(?:show me|find me|find|play|look for|search for)? ?(?:an? |some )?(?:youtube )?videos? (?:about|on|of|for|showing(?: me)?|that shows(?: me)?) (.+)") { video($0[0]) },
        Row("(?:search )?youtube(?: for)? (.+)") { video($0[0]) },
        Row("(?:play|find|find me|show me|search for|search|look up) (.+) on youtube") { video($0[0]) },
    ]

    private static let go = "((?:get|go|drive|walk|travel|cycle|bike|ride))"
    private static let trip = "drive|walk|way|trip|bike ride|train ride|bus ride|ride|train|bus"
    private static let like = "(?:(?: going to| gonna| supposed to)?(?: be)?(?: like)?|(?: looking| look))(?: outside| out)?"
    private static let kinds = "cold|warm|hot|sunny|windy|nice|icy|foggy|cloudy|dry|freezing"
    private static let place = "(?: (?:in|at|for|over in) ((?!the (?:morning|afternoon|evening)\\b)[a-z][^,]*?))??"
    private static let day = "((?: (?:on|for|in|at|over))?(?: (?:right now|now|today|tonight|tomorrow|this|next|the|week|weekend|morning|afternoon|evening|night|later|[a-z]+day))+)?"
    private static let now = " (?:open(?: right)? now|open today|open tonight|open|right now|now|tonight)"
    private static let here = "(?:near me|near here|nearby|around here|around me|close by|close to me|in the area|in my area)"

    // MARK: - What becomes of the words

    private static func route(_ place: String, by way: String = "") -> ReadyWay? {
        let ways = [("transit", "train|bus|tram|subway|public transport|transit"), ("walking", "walk|foot"), ("bicycling", "bike|cycle|ride a bike"), ("driving", "drive|car|taxi|cab")]
        var (goal, by) = (place, way)
        if let ending = byWhat.parts(of: place) { (goal, by) = (ending[0], ending[1]) }
        guard isPlace(goal) else { return nil }
        return ReadyWay(.route, goal.withoutArticle, mode: ways.first { WordPattern("(?i)\\b(?:\($0.1))\\b").matches(by) }?.0)
    }

    private static let byWhat = WordPattern("(?i)^(.+?) (?:by|on|with|in|using|taking) (?:a |the |my )?(train|bus|tram|subway|public transport|transit|foot|bike|car|taxi|cab)$")

    /// A name, or something that every town has. "How far is the deadline" and "how do I get to the settings" are about something else.
    static func isPlace(_ words: String) -> Bool {
        let small = words.lowercased(), all = small.spokenWords
        guard (1...6).contains(all.count), !elsewhere.matches(small) else { return false }
        if words.first?.isUppercase == true { return true }
        return towns.matches(small)
    }

    private static let elsewhere = WordPattern("""
    \\b(?:this|that|it|its|there|here|these|those|them|my|your|his|her|our|their|me|you|we|home|work|mars|moon|sun|and|then|if|because|when|with|than|\
    settings?|menu|page|screen|tab|window|file|folder|downloads?|desktop|documents|trash|finder|inbox|level|slide|chapter|section|line|end|top|bottom|next|last|first|meeting|\
    from|christmas|easter|thanksgiving|halloween|hanukkah|birthday|[a-z]+day)\\b|\
    ^(?:the )?(?:bookmarks?|history|preferences|applications|extensions?|.* mode)$
    """)
    private static let towns = WordPattern("""
    ^(?:the |an? )?(?:nearest |closest |next )?(?:[a-z]+ ){0,3}(?:airport|station|hospital|library|museum|harbou?r|beach|zoo|stadium|mall|downtown|city cent(?:er|re)|\
    town hall|university|campus|park|pharmacy|supermarket|post office|bakery|gym|cinema|theat(?:er|re)|church|market|embassy|port|ferry|lake|mountains?|castle|aquarium)$
    """)

    private static func weather(_ place: String, _ day: String) -> ReadyWay? {
        guard place.isEmpty || !elsewhere.matches(place.lowercased()) && place.spokenWords.count <= 4 else { return nil }
        let words = ["weather", place, day.trimmingCharacters(in: .whitespaces)].filter { !$0.isEmpty }
        return ReadyWay(.weather, words.joined(separator: " "))
    }

    private static func near(_ thing: String, _ when: String) -> ReadyWay? {
        let small = thing.lowercased()
        guard isTopic(thing), !vague.matches(small), !remark.matches(small), !thing.contains(",") else { return nil }
        return ReadyWay(.near, thing.withoutArticle + (when.contains("open") ? " open now" : "") + " near me")
    }

    private static func search(_ words: String) -> ReadyWay? { isTopic(words) ? ReadyWay(.search, words) : nil }
    private static func video(_ words: String) -> ReadyWay? { isTopic(words) ? ReadyWay(.video, words) : nil }

    /// Whether it says by itself what is meant. "Google it" is about something that only Claude can see.
    private static func isTopic(_ words: String) -> Bool { (1...12).contains(words.spokenWords.count) && !pointing.matches(words.lowercased()) }
    private static let pointing = WordPattern("^(?:maps|docs|drive|chrome|calendar|earth|translate|photos)$|\\b(?:this|that|it|these|those|them|him|her|here|there|my|and then|and (?:tell|show|open|put|write|send|add))\\b")
    private static let vague = WordPattern("\\b(?:files?|folders?|buttons?|links?|settings?|pages?|tabs?|apps?|words?|errors?|menus?|typos?|mistakes?|bugs?|match(?:es)?)\\b|^(?:anything|something|what|who|people|parking spot|do|does|did|have|has|how|why|when)\\b|\\b(?:at the|do they|happened|happening)\\b")

    /// "Someone is following me around here": that asks for nothing, and must not stand in anybody's history.
    private static let remark = WordPattern("^(?:i|im|ive|id|i'm|i've|i'd|we|we're|he|she|they|my|our|somebody|someone|nobody|no one|everybody|everyone|it|it's|there(?:'s| is| was| are| were)?)\\b")

    // MARK: - The sentence

    /// One sentence without its politeness, with "what's" written out. Nil if there is more than one.
    static func core(of sentence: String) -> String? {
        let text = sentence.replacingOccurrences(of: "\u{2019}", with: "'").trimmingCharacters(in: .whitespacesAndNewlines.union(CharacterSet(charactersIn: ".?!")))
        guard !text.isEmpty, text.count <= 140, !text.contains(where: { ".?!;:\n\"".contains($0) }) else { return nil }
        let written = apostrophes.reduce(text) { $1.0.replacing(in: $0, with: $1.1) }
        return trims.reduce(written) { $1.replacing(in: $0, with: "") }
    }

    private static let apostrophes = [(WordPattern("(?i)\\b(what|how|where)'s\\b"), "$1 is"), (WordPattern("(?i)\\b(what|how|where)'ll\\b"), "$1 will"), (WordPattern("\\s+"), " ")]
    private static let fromHere = "from (?:here|my (?:current )?location|my place|where i am|where i'm at|where i am at|where i'm)(?: right now| now| at now)?"
    private static let trims = [
        WordPattern("""
        (?i)^(?:(?:hey|hi|okay|ok|so|um|uh|please|wisp|and|well|now|just)[ ,]+)*(?:(?:can|could|would|will) you (?:please |quickly |just )?)?(?:please )?\
        (?:(?:tell me|let me know|do you know|i wonder|i want to know|i would like to know|check|look up)(?: (?=how |where |what |if |is |will )))?
        """),
        WordPattern("(?i)[ ,]+(?:please|thanks|thank you|for me|wisp|again)$"),
        WordPattern("(?i) (?:\(fromHere)|if i leave (?:right )?now)$"),
        WordPattern("(?i) \(fromHere)(?= to )"),
    ]
}

private extension String {
    /// "The airport" and "airport" find the same.
    var withoutArticle: String { WordPattern("(?i)^(?:the|an?|some|any) ").replacing(in: self, with: "") }
}
