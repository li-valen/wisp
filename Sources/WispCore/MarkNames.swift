/// A mark on a screen as somebody would call it: "the Share ring", "number two".
public struct MarkName: Equatable, Sendable {
    public enum Kind: Equatable, Sendable { case ring, frame, pin(Int), arrow, line, highlight }

    public let label: [String]
    public let kind: Kind

    public init(_ label: String, _ kind: Kind) { (self.label, self.kind) = (label.spokenWords, kind) }

    /// Between a mark and what it is on.
    fileprivate static let links: Set<String> = ["around", "on", "at", "over", "under", "beside", "near", "by", "for", "of", "called", "named"]
    fileprivate static let things: Set<String> = ["button", "icon", "link", "tab", "menu", "field", "word", "text"]
    fileprivate static let counted: Set<String> = ["number", "step", "pin", "mark"]
    fileprivate static let numbers = ["one", "two", "three", "four", "five", "six", "seven", "eight", "nine"]

    /// These can be something in an app as well, so the mark has to be one of that kind.
    fileprivate func isCalled(_ noun: String) -> Bool {
        switch noun {
        case "frame", "box": kind == .frame
        case "line", "underline", "curve", "tangent": kind == .line
        case "highlight": kind == .highlight || kind == .line
        case "arrow": kind == .arrow
        case "pin", "number", "step": if case .pin = kind { true } else { false }
        case "ring", "circle": kind == .ring || kind == .frame
        default: ["mark", "drawing"].contains(noun)
        }
    }

    /// All words that a sentence about these can have.
    static func words(for marks: [MarkName]) -> Set<String> {
        marks.isEmpty ? [] : links.union(things).union(counted).union(numbers).union(marks.flatMap(\.label)).union(["frame", "box", "line", "underline", "curve", "tangent"])
    }
}

/// "Clear the Share ring", "remove number two".
extension MarkWords {
    /// The place in `marks` of the one that this sentence wants gone, and nothing else. Nil if it is none of them.
    /// - Parameter marks: The names of all that can be seen, the newest first. Of two with the same name the first one is meant.
    public static func erased(by sentence: String, among marks: [MarkName]) -> Int? {
        guard !marks.isEmpty, let said = unwanted(in: core(of: sentence)) else { return nil }
        let words = said.first.map(owners.contains) == true ? said.dropFirst() : said
        if let number = number(in: words) { return marks.firstIndex { $0.kind == .pin(number) } }
        guard let first = words.first, let last = words.last else { return nil }
        // By its kind alone only what an app hardly has.
        if words.count == 1 { return ["ring", "circle", "arrow", "highlight"].contains(first) ? marks.firstIndex { $0.isCalled(first) } : nil }
        if let link = words.dropFirst().first, MarkName.links.contains(link) {
            return index(of: words.dropFirst(2), called: first, among: marks) ?? index(of: words.dropLast(), called: last, among: marks)
        }
        return index(of: words.dropLast(), called: last, among: marks)
    }

    /// "Number two", "step 2", "pin number two".
    private static func number(in words: Words) -> Int? {
        guard words.count >= 2, let last = words.last, words.dropLast().allSatisfy(MarkName.counted.contains) else { return nil }
        return MarkName.numbers.firstIndex(of: last).map { $0 + 1 } ?? Int(last)
    }

    /// The whole label counts before a part of it.
    private static func index(of name: Words, called noun: String, among marks: [MarkName]) -> Int? {
        let name = name.first == "the" ? name.dropFirst() : name
        let short = name.last.map(MarkName.things.contains) == true ? name.dropLast() : name
        let options = marks.indices.filter { marks[$0].isCalled(noun) }
        for wanted in [Array(name), Array(short)] where !wanted.isEmpty {
            if let exact = options.first(where: { marks[$0].label == wanted }) { return exact }
            if let part = options.first(where: { marks[$0].label.holds(wanted) }) { return part }
        }
        return nil
    }
}

private extension [String] {
    func holds(_ part: [String]) -> Bool { count >= part.count && (0 ... count - part.count).contains { self[$0 ..< $0 + part.count] == part[...] } }
}
