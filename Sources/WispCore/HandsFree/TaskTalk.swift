/// What is said in the room while Wisp works. Most of it is for somebody else, or a game says it, so a sentence only counts if it can hardly be for anybody but
/// Wisp: it has its name, or it is an order or a correction that is about nobody in the room. English, as all that Wisp understands by itself.
public enum TaskTalk {
    /// "Wisp, use the left one", "what does kernel mean, Wisp?".
    public static func isNamed(_ sentence: String) -> Bool {
        let words = sentence.spokenWords.drop(while: before.contains)
        return words.first.map(names.contains) ?? false || words.count > 1 && words.last.map(names.contains) ?? false
    }

    /// "Use the left one", "no, the other one", "don't close it". Not "tell her that I am late", and no question: those are for others as well, so they need the name.
    public static func isForWisp(_ sentence: String) -> Bool {
        if isNamed(sentence) { return true }
        var words = sentence.spokenWords[...]
        while let polite = asking.first(where: { words.starts(with: $0) }) { words = words.dropFirst(polite.count) }
        let isCorrection = words.first.map(corrections.contains) ?? false
        words = words.drop { before.contains($0) || corrections.contains($0) }
        guard words.count > 1 || isCorrection && !words.isEmpty, words.allSatisfy({ !people.contains($0) }), !sentence.contains("?") else { return false }
        return isCorrection || words.first.map(orders.contains) ?? false
    }

    /// Whether it is about the program that plays or clicks just now. Everything else can wait until that is over.
    public static func isAboutProgram(_ sentence: String) -> Bool {
        let words = sentence.spokenWords.drop { before.contains($0) || names.contains($0) }
        return words.first.map(corrections.contains) ?? false || words.contains(where: playing.contains)
    }

    /// The recognizer writes "Wiz" now and then.
    private static let names: Set<String> = ["wisp", "whisp", "wisps", "wiz", "wist"]
    private static let before: Set<String> = ["hey", "ok", "okay", "um", "uh", "so", "well", "and", "also", "then", "now", "please", "just", "oh", "hm", "yes", "yeah", "actually"]
    private static let asking = [["can", "you"], ["could", "you"], ["would", "you"], ["will", "you"], ["i", "want", "you", "to"], ["you", "can"], ["you", "should"]]
    private static let corrections: Set<String> = ["no", "not", "dont", "don't", "instead", "wrong", "wait"]
    private static let orders: Set<String> = [
        "use", "take", "pick", "choose", "try", "click", "press", "tap", "open", "close", "go", "scroll", "type", "write", "add", "put", "make", "change", "set", "move", "copy", "paste", "send", "save", "delete",
        "remove", "skip", "undo", "search", "find", "look", "show", "read", "draw", "select", "drag", "start", "finish", "continue", "keep", "leave", "ignore", "turn", "switch", "zoom", "rename", "insert", "attach",
        "reply", "mark", "play", "aim", "avoid", "hurry", "rather",
    ]
    /// Whoever talks about these talks to somebody.
    private static let people: Set<String> = [
        "you", "your", "yours", "he", "him", "his", "she", "her", "hers", "we", "us", "our", "they", "them", "their", "mom", "mum", "dad", "guys", "honey", "babe", "man", "dude", "home", "dinner", "lunch", "bed", "dog",
        "cat", "baby", "kids", "door", "dishes", "food", "water", "tonight",
    ]
    private static let playing: Set<String> = [
        "only", "game", "play", "playing", "played", "click", "clicking", "clicks", "faster", "slower", "level", "score", "round", "aim", "shoot", "jump", "bomb", "bombs", "tile", "tiles", "target", "targets", "restart",
    ]
}
