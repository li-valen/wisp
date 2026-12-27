import Foundation

/// Finds words in the lines of a page, menus and side parts included.
struct PageSearch {
    /// Lines shown before and after one that fits.
    private static let around = (before: 1, after: 2)
    /// Shorter words are mostly such as "the" and "for".
    private static let shortestWord = 4

    let lines: PageLines
    /// The same lines without addresses: "index" stands in many of those.
    private let words: [String]
    /// For each line the last heading above it in the same part, and the first row of its table.
    private let headings: [Int?], tables: [Int?]

    init(_ page: PageNode) {
        (lines, words) = (PageWriter.lines(of: page, .full), PageWriter.lines(of: page, .fullBare).texts.map(Self.folded))
        var (headings, tables) = ([Int?](), [Int?]())
        // The text goes on after a menu, and with it what its last heading was.
        var last: [Int?: Int] = [:], table: Int?
        for (index, text) in lines.texts.enumerated() {
            if text.hasPrefix("#") { last[lines.places[index]?.number] = index }
            table = text.hasPrefix("|") ? table ?? index : nil
            headings.append(last[lines.places[index]?.number])
            tables.append(table)
        }
        (self.headings, self.tables) = (headings, tables)
    }

    /// The whole phrase if it is there, or else all of its words in one line, or else the lines with most of its long words.
    func matches(_ wanted: String) -> (lines: [Int], isExact: Bool) {
        let phrase = Self.folded(wanted), whole = words.indices.filter { words[$0].contains(phrase) }
        guard whole.isEmpty else { return (whole, true) }
        let all = phrase.split { !$0.isLetter && !$0.isNumber }.map(String.init)
        let long = all.filter { $0.count >= Self.shortestWord }
        let wanted = long.isEmpty ? all : long
        guard !wanted.isEmpty else { return ([], false) }
        let counts = words.map { line in wanted.filter(line.contains).count }
        let most = counts.max() ?? 0
        return (most == 0 ? [] : counts.indices.filter { counts[$0] == most }, false)
    }

    /// The lines to show, in their order: what fits, what is around it, its heading, and the head of its table. Goes no further than there is
    /// room, because a page can have thousands of places that fit.
    func lines(around found: [Int], limit: Int) -> (shown: [Int], isCut: Bool) {
        var (shown, left) = (Set<Int>(), limit)
        for index in found {
            for line in context(of: index) where !shown.contains(line) {
                left -= lines.texts[line].utf8.count + 1
                guard left >= 0 || shown.isEmpty else { return (shown.sorted(), true) }
                shown.insert(line)
            }
        }
        return (shown.sorted(), false)
    }

    private func context(of index: Int) -> AnySequence<Int> {
        let place = lines.places[index]
        if isHeading(index) {
            // With the headings below it. Where the levels are not known, up to the next one.
            let level = level(index)
            return AnySequence((index..<lines.texts.count).lazy.prefix { line in
                line == index || lines.places[line] != place || !isHeading(line) || self.level(line) > level
            }.filter { lines.places[$0] == place })
        }
        let heading = headings[index].map { [$0] } ?? []
        // The first row of a table and the line below it say what the columns are.
        if let head = tables[index] { return AnySequence(heading + Array(head..<min(head + 2, index)) + [index]) }
        let before = (index - Self.around.before..<index).filter { $0 >= 0 && lines.places[$0] == place }
        let after = (index...index + Self.around.after).prefix {
            $0 == index || $0 < lines.texts.count && lines.places[$0] == place && !isHeading($0)
        }
        return AnySequence(heading + before + after)
    }

    private func level(_ index: Int) -> Int { lines.texts[index].prefix { $0 == "#" }.count }
    private func isHeading(_ index: Int) -> Bool { lines.texts[index].hasPrefix("#") }

    private static func folded(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
    }
}
