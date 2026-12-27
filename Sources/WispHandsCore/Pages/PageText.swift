import Foundation

/// What of a page goes to Claude: all of it if that fits, or the parts about something.
struct PageText: Equatable {
    /// From the page.
    let text: String
    /// What is missing and how to get at it, in Wisp's own words. Nil if nothing is.
    let note: String?

    /// Of a whole page. 10,000 words are about 58,000 characters with their addresses.
    static let wholeLimit = 60_000
    static let passagesLimit = 20_000
    /// For the headings of what was cut.
    static let headingsLimit = 3_000
    static let gap = "…"

    // MARK: - All of it

    static func whole(of page: PageNode, limit: Int = wholeLimit) -> PageText {
        let full = PageWriter.lines(of: page).joined(separator: "\n")
        guard full.count > limit else { return PageText(text: full, note: nil) }
        // They are a tenth of an article and more than a third of a page full of links.
        let lines = PageWriter.lines(of: page, withAddresses: false), text = lines.joined(separator: "\n")
        guard text.count > limit else {
            return PageText(text: text, note: "The addresses of its links are left out, because it is long. \(more)")
        }
        let start = begin(of: lines, limit: limit)
        let headings = headings(in: lines.dropFirst(start.count))
        let note = "It is too long: this is about \(max(start.joined().count * 100 / text.count, 1))% of it"
            + (headings.isEmpty ? ". " : ", and at the end the headings of what is missing. ") + more
        return PageText(text: (start + [gap] + headings).joined(separator: "\n"), note: note)
    }

    private static let more = "To see the parts about something, with their links, read page \"words to look for\"."

    private static func begin(of lines: [String], limit: Int) -> [String] {
        var left = limit
        let start = lines.prefix { line in
            left -= line.count + 1
            return left >= 0
        }
        // One paragraph can be longer than all that there is room for.
        let used = start.reduce(0) { $0 + $1.count + 1 }
        guard start.count < lines.count, used < limit / 2 else { return Array(start) }
        return start + [String(lines[start.count].prefix(limit - used))]
    }

    private static func headings(in lines: ArraySlice<String>) -> [String] {
        let longest = 80
        var left = headingsLimit
        return lines.lazy.filter { $0.hasPrefix("#") }.map { String($0.prefix(longest)) }.prefix { line in
            left -= line.count + 1
            return left >= 0
        }
    }

    // MARK: - The parts about something

    static func passages(about wanted: String, in page: PageNode, limit: Int = passagesLimit) -> PageText {
        let lines = PageWriter.lines(of: page).filter { $0 != PageWriter.aroundNote }
        let places = PageSearch(lines).places(of: wanted)
        guard !places.isEmpty else {
            let headings = headings(in: lines[...])
            let note = "Those words are nowhere on the page" + (headings.isEmpty ? "." : ". These are its headings.")
            return PageText(text: headings.joined(separator: "\n"), note: note + " Try other words, or read page for all of it.")
        }
        var (parts, last, left) = ([String](), -1, limit)
        for index in places {
            left -= lines[index].count + 1
            guard left >= 0 || parts.isEmpty else {
                return PageText(text: parts.joined(separator: "\n"), note: "There are more places like these. Look for something more exact to see them.")
            }
            if last >= 0, index > last + 1 { parts.append(gap) }
            parts.append(String(lines[index].prefix(limit)))
            last = index
        }
        return PageText(text: parts.joined(separator: "\n"), note: "These are only the parts about that.")
    }
}

/// Finds words in the lines of a page.
private struct PageSearch {
    /// Lines shown before and after one that fits.
    private static let around = (before: 1, after: 2)
    /// Shorter words are mostly such as "the" and "for".
    private static let shortestWord = 4

    private let lines: [String]

    init(_ lines: [String]) { self.lines = lines }

    /// The lines to show, in their order: what fits, what is around it, its heading, and the head of its table.
    func places(of wanted: String) -> [Int] {
        let found = matches(wanted)
        return Set(found.flatMap(context)).sorted()
    }

    /// The whole phrase if it is there, or else all of its words in one line, or else the lines with most of its long words.
    private func matches(_ wanted: String) -> [Int] {
        let folded = lines.map(Self.folded), phrase = Self.folded(wanted)
        let whole = folded.indices.filter { folded[$0].contains(phrase) }
        guard whole.isEmpty else { return whole }
        let all = phrase.split { !$0.isLetter && !$0.isNumber }.map(String.init)
        let long = all.filter { $0.count >= Self.shortestWord }
        let words = long.isEmpty ? all : long
        guard !words.isEmpty else { return [] }
        let counts = folded.map { line in words.filter(line.contains).count }
        let most = counts.max() ?? 0
        return most == 0 ? [] : counts.indices.filter { counts[$0] == most }
    }

    private func context(of index: Int) -> [Int] {
        if isHeading(index) {
            // With the headings below it. Where the levels are not known, up to the next one.
            let end = lines[(index + 1)...].firstIndex { $0.hasPrefix("#") && Self.level($0) <= Self.level(lines[index]) } ?? lines.endIndex
            return Array(index..<end)
        }
        let heading = lines[...index].lastIndex { $0.hasPrefix("#") }.map { [$0] } ?? []
        guard !isRow(index) else { return heading + tableHead(above: index) + [index] }
        let before = (index - Self.around.before..<index).filter { $0 >= 0 }
        let after = (index...index + Self.around.after).prefix { $0 < lines.count && ($0 == index || !isHeading($0)) }
        return heading + before + after
    }

    /// The first row of the table and the line below it, which say what the columns are.
    private func tableHead(above index: Int) -> [Int] {
        let start = (lines[..<index].lastIndex { !$0.hasPrefix("|") } ?? -1) + 1
        return Array(start..<min(start + 2, index))
    }

    private static func level(_ heading: String) -> Int { heading.prefix { $0 == "#" }.count }
    private func isHeading(_ index: Int) -> Bool { lines[index].hasPrefix("#") }
    private func isRow(_ index: Int) -> Bool { lines[index].hasPrefix("|") }

    private static func folded(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
    }
}
