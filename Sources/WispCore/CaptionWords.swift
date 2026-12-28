/// Finds "captions off" and "turn on the captions", and says whether they are wanted. Only a whole sentence counts: "turn on the captions in
/// YouTube" is for Claude. English, as all sentences that Wisp understands by itself.
public enum CaptionWords {
    /// "#" stands for the name.
    private static let turning = ["# on", "turn on #", "turn # on", "turn # back on", "turn # on again", "switch on #", "switch # on", "put # on", "put on #"]
    private static let on = turning + ["show #", "show me #", "use #", "enable #", "start #", "bring back #", "bring # back", "i want #", "with #"]
    private static let off = turning.filter { !$0.contains("back") && !$0.contains("again") && !$0.hasPrefix("put") }.map {
        $0.replacing(" on", with: " off")
    } + [
        "hide #", "stop #", "stop showing #", "don't show #", "don't show me #", "do not show #", "disable #", "remove #", "get rid of #", "no #", "no more #",
        "without #", "i don't want #", "i don't need #",
    ]
    private static let names = ["captions", "caption", "closed captions", "subtitles"].flatMap { name in ["", "the ", "your "].map { $0 + name } }
    private static let asking = ["", "can you ", "could you ", "just "]
    private static let ending = ["", " again", " now", " from now on"]

    private static let known: [String: Bool] = {
        let all = [(true, on), (false, off)].flatMap { isOn, frames in
            frames.flatMap { frame in names.flatMap { name in sentences(frame.replacing("#", with: name)).map { ($0, isOn) } } }
        }
        return Dictionary(all) { first, _ in first }
    }()

    /// The words that one can begin with.
    private static let starts = Set(known.keys.compactMap { $0.split(separator: " ").first })

    private static func sentences(_ words: String) -> [String] { asking.flatMap { start in ending.map { start + words + $0 } } }
    private static func words(of sentence: String) -> String { TutorWords.core(of: sentence).joined(separator: " ") }

    public static func wish(in sentence: String) -> Bool? {
        let words = words(of: sentence)
        // Every question comes by here, and only these need the long list.
        guard words.contains("caption") || words.contains("subtitle") else { return nil }
        return known[words]
    }

    /// Whether it could be about the captions of a video as well, so that it is only for Wisp if it changes something.
    public static func mayMeanAVideo(_ sentence: String) -> Bool { !words(of: sentence).contains("your ") }

    /// Whether a sentence that is still being said is a wish, or can become one with more words.
    public static func mayBecomeWish(_ soFar: String) -> Bool {
        let words = words(of: soFar)
        // It is asked for every word that is heard, and hardly any question begins like one of these.
        if let end = words.firstIndex(of: " "), !starts.contains(words[..<end]) { return false }
        return known.keys.contains { $0.hasPrefix(words) }
    }
}
