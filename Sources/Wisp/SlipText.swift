import AppKit
import CoreText
import WispCore

/// Words for a slip beside the ember, broken into lines. A slip has four of them at most. What is longer goes on several slips, one after
/// the other, and nothing is cut off.
struct SlipText: Equatable {
    static let font = NSFont.systemFont(ofSize: 14, weight: .medium)

    let lines: [String]
    /// Of the whole slip, with the paper around the words.
    let size: CGSize
    /// How long it stands there at least.
    let readingTime: Duration

    private init(_ lines: [String]) {
        self.lines = lines
        let boxes = lines.map(Self.measured)
        let words = CGSize(width: boxes.map(\.width).max() ?? 0, height: boxes.map(\.height).reduce(0, +))
        // Even numbers, so that the middle of the slip is on a whole point and the letters are sharp on any display.
        size = CGSize(width: Self.even(words.width + PaperSlip.padding.width * 2), height: Self.even(words.height + PaperSlip.padding.height * 2))
        readingTime = Self.readingTime(for: lines.joined(separator: " "))
    }

    var words: String { lines.joined(separator: " ") }

    // MARK: - Making them

    /// One slip for each part of a sentence, cut where a speaker would take a breath.
    static func pieces(of sentence: String) -> [SlipText] {
        let text = sentence.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        guard !text.isEmpty else { return [] }
        if let whole = fitted(text) { return [whole] }
        for length in lengths {
            let slips = breaths(in: text, longest: length).map(fitted)
            if !slips.contains(nil) { return slips.compactMap { $0 } }
        }
        // One word that is longer than a slip, such as an address, or a language without blanks.
        let lines = broken(text, width: room)
        return stride(from: 0, to: lines.count, by: mostLines).map { SlipText(Array(lines[$0 ..< min($0 + mostLines, lines.count)])) }
    }

    /// What the voice says. A sentence that needs several slips is cut where the voice takes a breath, so that each one can come up with the
    /// first word on it.
    /// - Parameter length: How much the voice says in one breath, see `BreathGroups`.
    static func captions(of sentence: String, breath length: Int) -> [SlipText] {
        let text = sentence.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        if let whole = fitted(text) { return text.isEmpty ? [] : [whole] }
        let slips = breaths(in: text, longest: length).reduce(into: [String]()) { slips, breath in
            let longer = slips.last.map { ($0.hasSuffix(goesOn) ? String($0.dropLast(goesOn.count)) : $0) + " " + breath }
            if let longer, fitted(longer) != nil { slips[slips.count - 1] = longer } else { slips += [breath] }
        }.map(fitted)
        return slips.contains(nil) ? pieces(of: text) : slips.compactMap { $0 }
    }

    /// The person's own words. They only stand there until the answer begins, so there is one slip, and the end of a long one is left out.
    /// - Parameter sender: Who asks, if it is not the person.
    static func question(_ words: String, from sender: String? = nil) -> SlipText? {
        let text = words.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        guard !text.isEmpty else { return nil }
        let quoted = (sender.map { "\($0): " } ?? "") + "“\(text)”"
        if let whole = fitted(quoted) { return whole }
        let lines = Array(broken(quoted, width: room).prefix(mostLines))
        return SlipText(lines.dropLast() + [ending(lines[lines.count - 1])])
    }

    /// Whole words only, where there are any.
    private static func ending(_ line: String) -> String {
        var kept = line
        while !kept.isEmpty, measured(kept + "…”").width > room { kept = kept.lastIndex(of: " ").map { String(kept[..<$0]) } ?? String(kept.dropLast()) }
        return kept.trimmingCharacters(in: CharacterSet(charactersIn: " ,;:")) + "…”"
    }

    // MARK: - Breaking

    private static let mostLines = CompanionMetrics.bubbleMaxLines
    private static let room = CompanionMetrics.bubbleMaxWidth - PaperSlip.padding.width * 2
    /// How many letters four lines take, tried from the longest on.
    private static let lengths = [112, 100, 88, 76, 64]

    private static let goesOn = " …"

    /// `BreathGroups` ends an open part with a comma for the voice. On paper it gets its own words back, and a sign that more comes.
    private static func breaths(in text: String, longest: Int) -> [String] {
        var words = text.split(separator: " ")[...]
        return BreathGroups.split(text, longest: longest).map { part in
            let count = part.split(whereSeparator: \.isWhitespace).count
            defer { words = words.dropFirst(count) }
            let own = words.prefix(count).joined(separator: " ")
            let isOpen = words.count > count && own.last.map { $0.isLetter || $0.isNumber } == true
            return isOpen ? own + goesOn : own
        }
    }

    /// On as few lines as possible, all about equally long, so that no word stands alone on the last one. Nil if it needs too many.
    private static func fitted(_ text: String) -> SlipText? {
        let lines = broken(text, width: room)
        guard lines.count <= mostLines else { return nil }
        guard lines.count > 1 else { return SlipText(lines) }
        var (narrow, wide, best) = (room / CGFloat(lines.count + 1), room, lines)
        while wide - narrow > 4 {
            let middle = (narrow + wide) / 2
            let attempt = broken(text, width: middle)
            let isAsGood = attempt.count <= lines.count && attempt.allSatisfy { measured($0).width <= middle + 0.5 }
            if isAsGood { (wide, best) = (middle, attempt) } else { narrow = middle }
        }
        return SlipText(best)
    }

    private static func broken(_ text: String, width: CGFloat) -> [String] {
        let words = NSAttributedString(string: text, attributes: [.font: font])
        let setter = CTTypesetterCreateWithAttributedString(words)
        var (lines, start): ([String], Int) = ([], 0)
        while start < words.length {
            let count = max(CTTypesetterSuggestLineBreak(setter, start, width), 1)
            lines += [words.attributedSubstring(from: NSRange(location: start, length: count)).string.trimmingCharacters(in: .whitespaces)]
            start += count
        }
        return lines.filter { !$0.isEmpty }
    }

    private static func measured(_ line: String) -> CGSize {
        var (ascent, descent, leading): (CGFloat, CGFloat, CGFloat) = (0, 0, 0)
        let width = CTLineGetTypographicBounds(
            CTLineCreateWithAttributedString(NSAttributedString(string: line, attributes: [.font: font])), &ascent, &descent, &leading
        )
        return CGSize(width: width, height: (ascent + descent + leading).rounded(.up))
    }

    private static func even(_ length: CGFloat) -> CGFloat { (length / 2).rounded(.up) * 2 }

    // MARK: - Reading

    private enum Pace {
        static let letter: Duration = .milliseconds(50)
        /// A Chinese, Japanese or Korean sign says as much as several letters.
        static let sign: Duration = .milliseconds(150)
        static let atLeast: Duration = .milliseconds(1200)
        static let signs: [ClosedRange<UInt32>] = [0x3040 ... 0x30FF, 0x3400 ... 0x9FFF, 0xAC00 ... 0xD7AF, 0x20000 ... 0x3FFFF]
    }

    private static func readingTime(for text: String) -> Duration {
        let signs = text.unicodeScalars.count { scalar in Pace.signs.contains { $0.contains(scalar.value) } }
        return max(Pace.atLeast, Pace.sign * signs + Pace.letter * max(text.count - signs, 0))
    }
}
