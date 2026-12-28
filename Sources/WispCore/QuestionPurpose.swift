/// What somebody wants with a question, as far as Wisp can tell by itself: only an answer, or that something is done. It counts once Claude
/// has read what strangers wrote. English only: a sentence in another language is never more than `unclear`.
///
/// Hand it the person's own words, never text from a page or an answer.
public enum QuestionPurpose: Equatable, Sendable {
    /// Plainly only an answer.
    case answer
    /// Plainly that something is done.
    case deed
    case unclear

    public init(of question: String) {
        let sentences = Sentence.all(in: question)
        if sentences.contains(where: \.wantsDeed) {
            self = .deed
        } else {
            self = !sentences.isEmpty && sentences.allSatisfy(\.wantsAnswer) ? .answer : .unclear
        }
    }
}

/// One sentence, cut where another wish can begin. A word like "order", "change" or "open" says something about that only at the beginning of
/// such a part: "what does the order cost?" wants nothing done.
private struct Sentence {
    private enum Link {
        case start
        /// After a comma or "then".
        case next
        /// After "and". In a question that often goes on with the same one: "how do I copy and paste it?"
        case joined
    }

    private let parts: [(words: String, link: Link)]

    static func all(in question: String) -> [Sentence] {
        ends.replacing(in: question, with: "\n").split(separator: "\n").map(Sentence.init).filter { !$0.parts.isEmpty }
    }

    private init(_ text: Substring) {
        var parts: [(words: [String], link: Link)] = []
        for piece in text.split(whereSeparator: { ",:".contains($0) }) {
            parts.append(([], .next))
            for word in String(piece).spokenWords {
                switch word {
                case "then", "afterwards": parts.append(([], .next))
                case "and", "or", "but": parts.append(([], .joined))
                default: parts[parts.count - 1].words.append(word)
                }
            }
        }
        self.parts = parts.filter { !$0.words.isEmpty }.enumerated().map { index, part in
            (PageWords.core(of: part.words.joined(separator: " ")), index == 0 ? .start : part.link)
        }
    }

    var wantsDeed: Bool {
        parts.contains { part in
            switch part.link {
            case .start: Self.order.matches(part.words) || Self.verbWithObject.matches(part.words) || Self.moves.matches(part.words) || Self.belongs.matches(part.words)
            case .next: Self.verbWithObject.matches(part.words) || Self.moves.matches(part.words)
            case .joined: !Self.asking.matches(parts[0].words) && (Self.verbWithObject.matches(part.words) || Self.moves.matches(part.words))
            }
        }
    }

    /// Only if nothing in it could be a wish.
    var wantsAnswer: Bool {
        guard let first = parts.first?.words, Self.asking.matches(first) || Self.telling.matches(first) else { return false }
        return !parts.contains { Self.verb.matches($0.words) || Self.suggestion.matches($0.words) || Self.target.matches($0.words) }
    }

    // MARK: - The words

    private static let ends = WordPattern("[.?!;]+(?=\\s|$)")

    /// How a sentence begins that asks something.
    private static let asking = WordPattern("""
    ^(?:whats?|whatre|what|where|wheres|when|whens|why|whys|who|whos|whose|which|how|hows|is|are|was|were|isnt|arent|wasnt|do|does|did|dont|doesnt|didnt|\
    has|have|had|am|can|could|should|would|will|may|might|about|explain|describe)\\b
    """)
    /// How one begins that wants something told.
    private static let telling = WordPattern("^(?:summari[sz]e|sum up|recap|tl ?dr|read|skim|list|compare|translate|give me)\\b")

    /// At the beginning of a sentence they are hardly anything else.
    private static let orders = """
    open|close|click|tap|press|type|write|send|reply|respond|paste|put|save|add|insert|remove|delete|make|create|buy|pay|purchase|download|upload|\
    install|fill|submit|go|enter|select|choose|pick|rename|remind|schedule|scroll|launch|switch|enable|disable|subscribe|unsubscribe|search|google|look for|look up|\
    take me|bring me|bring up|do it|do this for|do that for|yes|yeah|yep
    """
    /// "Order status?" and "text on the button" want nothing done.
    private static let nounsToo = """
    order|book|share|post|copy|print|export|mail|email|e mail|message|text|call|use|play|pause|start|stop|set|turn|change|move|drag|sign|log|join|store
    """
    private static let order = WordPattern("^(?:\(orders))\\b")
    private static let verb = WordPattern("^(?:\(orders)|\(nounsToo))\\b")
    private static let verbWithObject = WordPattern(
        "^(?:do it|(?:\(orders)|\(nounsToo)) (?:(?:up|down|on|off|in) )?(?:it|this|that|them|these|those|him|her|me|us|the|an?|my|all|both|one|two|three|[0-9]+))\\b"
    )
    /// "Get the numbers from this page into the table", "look the author up", "compare it with the one on Amazon": the thing is named before it is said what
    /// becomes of it.
    private static let moves = WordPattern("""
    ^(?:get|bring|pull|take|transfer|move|copy) .*\\b(?:into|onto|over to)\\b|^look .*\\bup (?:on|in|at|with)\\b|\
    ^compare .*\\b(?:with|to|against) .*\\b(?:on|at|from) (?!(?:this|that|the|these|those|last|an?|my|here|it|page|top|bottom)\\b)[a-z]
    """)
    /// "The deadlines should go into my calendar", "my essay needs three quotes from this page".
    private static let belongs = WordPattern("""
    ^(?!(?:what|which|where|when|why|who|how)\\b).*\\b(?:should|must|has to|have to|needs? to|ought to) (?:go|get|land|be put) (?:in|into|on|onto|to)\\b|\
    ^(?:my|our|the) [a-z]+(?: [a-z]+)? needs? .*\\bfrom (?:this|that|the|it)\\b
    """)
    /// "Why don't you just send it", "how about ordering two".
    private static let suggestion = WordPattern(
        "\\b(?:you|we|lets)(?: (?:just|please|also|now|maybe|simply|mind))* (?:\(orders)|\(nounsToo))\\b|^(?:how|what) about [a-z]+ing\\b"
    )
    /// "Summarize this article in an email to Anna".
    private static let target = WordPattern("""
    \\binto\\b|\\b(?:in|as|to) (?:(?:an?|my|the) )?(?:new |draft )?(?:notes?|e ?mail|message|document|doc|reminders?|calendar|file|list|spreadsheet|slack|word|pages)\\b
    """)
}
