import Foundation

/// What of a page goes to Claude: all of it if that fits, or the parts about something. All limits are in bytes of UTF-8, which for English are
/// as many as letters. A letter of Chinese has three and costs about as much as three.
struct PageText: Equatable {
    /// From the page.
    let text: String
    /// What is missing and how to get at it, in Wisp's own words. Nil if nothing is.
    let note: String?

    /// Of a whole page. 10,000 words are about 58,000 with their addresses.
    static let wholeLimit = 60_000
    static let passagesLimit = 20_000
    /// For the headings of what was cut.
    static let headingsLimit = 3_000
    static let gap = "…"

    // MARK: - All of it

    static func whole(of page: PageNode, limit: Int = wholeLimit) -> PageText {
        let full = PageWriter.lines(of: page), text = full.texts.joined(separator: "\n")
        let short = full.isShort ? "Menus, the foot of the page and what stands beside the text are shortened here and without addresses. " : ""
        guard text.utf8.count > limit else { return PageText(text: text, note: short.isEmpty ? nil : short + more) }
        // They are a tenth of an article and more than a third of a page full of links.
        let lines = PageWriter.lines(of: page, .bare).texts, bare = lines.joined(separator: "\n")
        guard bare.utf8.count > limit else {
            return PageText(text: bare, note: "The addresses of its links are left out, because it is long. \(short)\(more)")
        }
        let start = begin(of: lines, limit: limit)
        let headings = headings(in: lines.dropFirst(start.count))
        let part = max(start.reduce(0) { $0 + $1.utf8.count } * 100 / bare.utf8.count, 1)
        let note = "It is too long: this is about \(part)% of it"
            + (headings.isEmpty ? ". " : ", and at the end the headings of what is missing. ") + short + more
        return PageText(text: (start + [gap] + headings).joined(separator: "\n"), note: note)
    }

    private static let more = "To see the parts about something, with their links, read page \"words to look for\"."

    private static func begin(of lines: [String], limit: Int) -> [String] {
        let start = fitting(lines, limit), used = start.reduce(0) { $0 + $1.utf8.count + 1 }
        // One paragraph can be longer than all that there is room for.
        guard start.count < lines.count, used < limit / 2 else { return start }
        return start + [PageSigns.cut(lines[start.count], to: limit - used)]
    }

    private static func headings(in lines: ArraySlice<String>) -> [String] {
        let longest = 80
        return fitting(lines.lazy.filter { $0.hasPrefix("#") }.map { PageSigns.cut($0, to: longest) }, headingsLimit)
    }

    private static func fitting(_ lines: some Sequence<String>, _ limit: Int) -> [String] {
        var left = limit
        return Array(lines.prefix { line in
            left -= line.utf8.count + 1
            return left >= 0
        })
    }

    // MARK: - The parts about something

    static func passages(about wanted: String, in page: PageNode, limit: Int = passagesLimit) -> PageText {
        let search = PageSearch(page), found = search.matches(wanted)
        guard !found.lines.isEmpty else {
            let headings = headings(in: search.lines.texts[...])
            // What a click opens is not there for accessibility before.
            let note = "Those words are nowhere in the text that the page shows now. They may be in a part that is closed or comes later."
                + (headings.isEmpty ? "" : " These are its headings.")
            return PageText(text: headings.joined(separator: "\n"), note: note + " Try other words, or read page for all of it.")
        }
        let (shown, isCut) = search.lines(around: found.lines, limit: limit)
        let exact = found.isExact ? "These are only the parts about that." : "Nowhere do these words stand together. These are the lines with most of them."
        return PageText(
            text: written(shown, of: search.lines, limit),
            note: isCut ? "There are more places like these. Look for something more exact to see them." : exact
        )
    }

    /// With a gap where something is left out, and the name of the part that a line is in.
    private static func written(_ shown: [Int], of lines: PageLines, _ limit: Int) -> String {
        var (parts, last) = ([String](), -1)
        for index in shown {
            let place = lines.places[index], isElsewhere = last >= 0 ? lines.places[last] != place : place != nil
            if last >= 0, index > last + 1 || isElsewhere { parts.append(gap) }
            if isElsewhere, let place { parts.append(place.label) }
            parts.append(PageSigns.cut(lines.texts[index], to: limit))
            last = index
        }
        return parts.joined(separator: "\n")
    }
}
