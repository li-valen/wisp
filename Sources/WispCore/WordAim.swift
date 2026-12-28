import CoreGraphics

/// Finds the words that a sentence is about, close to where its mark was sent.
///
/// Claude reads places off a picture. In small letters it is often a line or some words off, and then a neat mark sits on the wrong words.
/// The app reads the picture, too, and compares. In doubt nothing moves: what is meant has to share clearly more words with the sentence than
/// what was marked.
public struct WordAim: Sendable {
    private let page: ReadPage

    /// A line with so many words is part of a text.
    private static let textLine = 7
    private static let mostWords = 9
    /// How far above or below the right line may be, in points and as a part of its height, and how close a mark on it is.
    private static let reach: CGFloat = 34, reachPart: CGFloat = 2.6, onLine: CGFloat = 14
    /// How far beside a text a ring and a highlighter may lie and still be about it.
    private static let beside: CGFloat = 20, behind: CGFloat = 500
    private static let leastShared = 3, leastLead = 2
    /// With nothing under a highlighter there is less to lose.
    private static let leastForNothing = 2
    /// What each word costs, and how many points further away cost as much as one word that is shared.
    private static let wordCost: CGFloat = 0.12, across: CGFloat = 400, down: CGFloat = 60

    public init(_ page: ReadPage) { self.page = page }

    // MARK: Words in a text

    /// The place of the words that are meant, or nil when the mark is right where it is, or nobody can tell.
    public func text(for sent: CGRect, saying sentence: String, isHighlighter: Bool) -> CGRect? {
        let scale = page.scale, wanted = MeantWords(sentence)
        let texts = page.lines.filter { $0.count >= Self.textLine }
        guard texts.contains(where: { isMeant(sent, on: $0, isHighlighter: isHighlighter, scale) }) else { return nil }
        let marked = page.words(in: sent)
        let options = texts.flatMap { line -> [(words: [ReadWord], value: CGFloat)] in
            let frame = line.frame, off = abs(frame.midY - sent.midY)
            guard off <= max(Self.reach * scale, frame.height * Self.reachPart) else { return [] }
            return Self.runs(of: line).map { ($0, value(of: $0, for: wanted, from: sent, scale)) }
        }
        guard let best = options.max(by: { $0.value < $1.value })?.words else { return nil }
        let found = wanted.shared(with: MeantWords(words: best.map(\.text))), known = wanted.shared(with: MeantWords(words: marked.map(\.text)))
        let isClear = marked.isEmpty ? isHighlighter && found.count >= Self.leastForNothing
            : found.count >= Self.leastShared && found.subtracting(known).count >= Self.leastLead && Self.worth(found) >= Self.worth(known) + Self.leastLead
        return isClear ? Self.whole(best, with: marked).frame : nil
    }

    /// What was marked on the same line stays marked, if the two meet.
    private static func whole(_ words: [ReadWord], with marked: [ReadWord]) -> [ReadWord] {
        let isMet = marked.contains(where: words.contains) && marked.allSatisfy { abs($0.frame.midY - words.frame.midY) < words.frame.height / 2 }
        let others = marked.filter { !words.contains($0) }
        return isMet && words.count + others.count <= mostWords + 2 ? words + others : words
    }

    /// How far beside a mark on a little word the right one may be, in points, and how long that is at least.
    private static let nextWord: CGFloat = 90, leastLetters = 4

    /// "and" was marked for "salt", right beside it. Nil if the words that are marked mean something themselves.
    public func neighbor(for sent: CGRect, saying sentence: String) -> CGRect? {
        let marked = page.words(in: sent), wanted = MeantWords(sentence)
        guard !marked.isEmpty, let line = page.lines.first(where: { $0.contains(marked[0]) }) else { return nil }
        if let number = number(before: marked, on: line, wanted) { return marked.frame.union(number.frame) }
        guard MeantWords(words: marked.map(\.text)).all.isEmpty else { return nil }
        let near = line.filter { word in
            let isSaid = wanted.shared(with: MeantWords(words: [word.text])).contains { $0.count >= Self.leastLetters || MeantWords.isNumber($0) }
            return isSaid && max(word.frame.minX - sent.maxX, sent.minX - word.frame.maxX) < Self.nextWord * page.scale
        }
        return near.min { abs($0.frame.midX - sent.midX) < abs($1.frame.midX - sent.midX) }?.frame
    }

    /// "euros" was marked, and "1,200" right before it was said.
    private func number(before marked: [ReadWord], on line: [ReadWord], _ wanted: MeantWords) -> ReadWord? {
        guard wanted.shared(with: MeantWords(words: marked.map(\.text))).allSatisfy({ !MeantWords.isNumber($0) }), let first = line.firstIndex(of: marked[0]), first > 0 else { return nil }
        let word = line[first - 1], shared = wanted.shared(with: MeantWords(words: [word.text]))
        return shared.contains(where: MeantWords.isNumber) && marked[0].frame.minX - word.frame.maxX < word.frame.height ? word : nil
    }

    private func isMeant(_ sent: CGRect, on line: [ReadWord], isHighlighter: Bool, _ scale: CGFloat) -> Bool {
        let frame = line.frame, end = isHighlighter ? Self.behind : Self.beside
        return abs(frame.midY - sent.midY) < Self.onLine * scale && sent.midX > frame.minX - Self.beside * scale && sent.midX < frame.maxX + end * scale
    }

    private static func runs(of line: [ReadWord]) -> [[ReadWord]] {
        line.indices.flatMap { first in (2 ... mostWords).compactMap { first + $0 <= line.count ? Array(line[first ..< first + $0]) : nil } }
    }

    private static func worth(_ shared: Set<String>) -> Int { shared.reduce(0) { $0 + (MeantWords.isNumber($1) ? 2 : 1) } }

    /// Numbers count twice, few words are better than many, and near ones better than others.
    private func value(of words: [ReadWord], for wanted: MeantWords, from sent: CGRect, _ scale: CGFloat) -> CGFloat {
        let shared = wanted.shared(with: MeantWords(words: words.map(\.text))), frame = words.frame
        let aside = max(0, frame.minX - sent.maxX, sent.minX - frame.maxX), off = abs(frame.midY - sent.midY)
        return CGFloat(Self.worth(shared)) - CGFloat(words.count) * Self.wordCost - aside / (Self.across * scale) - off / (Self.down * scale)
    }

    // MARK: Rows of a list

    /// The highest area that can be some rows of a list, how far those may be that are meant, and what they share with the sentence at least.
    private static let highestRows: CGFloat = 170, rowReach: CGFloat = 70, leastInRow = 2

    /// The rows of a list or a table that are meant, if the area that was sent has others in it. As wide as that one.
    public func rows(for sent: CGRect, saying sentence: String) -> CGRect? {
        let scale = page.scale, wanted = MeantWords(sentence)
        guard sent.height <= Self.highestRows * scale else { return nil }
        let near = rows(across: sent).filter { $0.frame.maxY > sent.minY - Self.rowReach * scale && $0.frame.minY < sent.maxY + Self.rowReach * scale }
        let shared = near.map { wanted.shared(with: MeantWords(words: $0.map(\.text))).count }, most = shared.max() ?? 0
        let meant = near.indices.filter { shared[$0] == most }, inside = near.indices.filter { sent.minY < near[$0].frame.midY && near[$0].frame.midY < sent.maxY }
        guard most >= Self.leastInRow, let first = meant.first, let last = meant.last, last - first == meant.count - 1, !inside.isEmpty, meant.count <= inside.count + 1,
              !meant.allSatisfy(inside.contains) else { return nil }
        let steps = zip(near, near.dropFirst()).map { $1.frame.midY - $0.frame.midY }
        guard let step = steps.min() else { return nil }
        let (top, bottom) = (near[first].frame.midY - step * 0.42, near[last].frame.midY + step * 0.42)
        return CGRect(x: sent.minX, y: top, width: sent.width, height: bottom - top)
    }

    /// The words between two sides, each row with all that stands on one height.
    private func rows(across sent: CGRect) -> [[ReadWord]] {
        let words = page.lines.joined().filter { $0.frame.midX > sent.minX && $0.frame.midX < sent.maxX }.sorted { $0.frame.midY < $1.frame.midY }
        return words.reduce(into: [[ReadWord]]()) { rows, word in
            guard let row = rows.last, word.frame.midY - row.frame.midY < row.frame.height / 2 else { return rows.append([word]) }
            rows[rows.count - 1] = row + [word]
        }
    }

    // MARK: Menus

    /// The menu bar, and a mark around a single name in it.
    private static let menuBar: CGFloat = 44, widestMenu: CGFloat = 170

    public func isOnMenuBar(_ sent: CGRect) -> Bool { sent.midY < Self.menuBar * page.scale }

    /// The menu that the sentence names, if the mark is around another one beside it.
    public func menu(for sent: CGRect, saying words: String) -> CGRect? {
        let scale = page.scale
        guard isOnMenuBar(sent), sent.width < Self.widestMenu * scale else { return nil }
        let names = page.lines.joined().filter { $0.frame.midY < Self.menuBar * scale && $0.text.first?.isUppercase == true }
        let said = Set(words.split { !$0.isLetter }.map(String.init))
        guard names.count > 2, !names.contains(where: { said.contains($0.text) && $0.frame.intersects(sent) }) else { return nil }
        let meant = names.filter { said.contains($0.text) }
        return meant.count == 1 ? meant[0].frame : nil
    }
}
