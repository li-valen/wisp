import Foundation
import WispCore
import XCTest

/// What a board is on the shelf: its file, its words, its name, and which ones go when there are too many.
final class ShelfEntryTests: XCTestCase {
    private let flow = ShelfEntry(
        title: "From click to page", kind: "flow", date: Date(timeIntervalSince1970: 1_798_000_000.25), isPinned: true,
        lines: ["@board flow \"From click to page\"", "@node a \"Say \\\"hi\\\" to Zürich\" start", "@node b \"DNS lookup\""]
    )

    private func entry(_ title: String, _ words: String = "", age: TimeInterval = 0, isPinned: Bool = false) -> ShelfEntry {
        ShelfEntry(
            title: title, kind: "flow", date: Date(timeIntervalSince1970: 1_798_000_000 - age), isPinned: isPinned,
            lines: ["@board flow \"\(title)\"", "@node a \"\(words)\""]
        )
    }

    // MARK: The file

    func testAFileGivesTheSameEntryBack() throws {
        let read = try ShelfEntry(json: try flow.json(), id: flow.id)
        XCTAssertEqual(read, flow)
        XCTAssertTrue(read.isPinned)
    }

    func testAFileHoldsNothingButTheBoard() throws {
        let fields = try XCTUnwrap(JSONSerialization.jsonObject(with: try flow.json()) as? [String: Any])
        XCTAssertEqual(Set(fields.keys), ["version", "title", "kind", "date", "isPinned", "lines"])
        XCTAssertEqual(fields["version"] as? Int, 1)
    }

    /// Files without the number are from boards that lost nothing.
    func testLinesThatGotLostAreCounted() throws {
        let math = ShelfEntry(title: "F", kind: "math", date: .now, lines: ["@board math \"F\"", "@math \"x = 1\""], lostLines: 2)
        XCTAssertEqual(try ShelfEntry(json: try math.json(), id: math.id), math)
        XCTAssertEqual(try ShelfEntry(json: try flow.json(), id: flow.id).lostLines, 0)
    }

    func testAFileFromANewerWispOrADamagedOneIsNotRead() throws {
        let whole = String(decoding: try flow.json(), as: UTF8.self)
        let newer = whole.replacingOccurrences(of: "\"version\" : 1", with: "\"version\" : 2")
        XCTAssertNotEqual(newer, whole)
        for text in [newer, String(whole.dropLast(20)), "", "{}", "[]", whole.replacingOccurrences(of: "@board", with: "@bored")] {
            XCTAssertThrowsError(try ShelfEntry(json: Data(text.utf8), id: UUID()), text)
        }
    }

    // MARK: Search

    func testEveryWordOnABoardIsFoundAndNothingElse() {
        for query in ["click", "PAGE from", "zurich", "dns", "look", "  ", "say hi", "lookup, page!"] { XCTAssertTrue(flow.matches(query), query) }
        for query in ["node", "start", "@board", "flow b", "click weather"] { XCTAssertFalse(flow.matches(query), query) }
    }

    func testMathIsFoundByItsLettersAndNotByItsLayout() {
        let math = ShelfEntry(title: "Rank and nullity", kind: "math", date: .now, lines: [
            #"@board math "Rank and nullity""#, #"@math "\ker T = \operatorname{span}(u_1, \dots, u_k)" "a basis of the kernel""#,
            #"@math "\left[\begin{array}{c|c} A & B \end{array}\right] \xrightarrow{R_2} \frac{\lambda}{2}" "since $\dim V = k$""#,
        ])
        for query in ["ker", "span", "kernel basis", "lambda", "dim v", "u_1", "rank"] { XCTAssertTrue(math.matches(query), query) }
        for query in ["left", "begin", "array", "operatorname", "frac", "xrightarrow", "math"] { XCTAssertFalse(math.matches(query), query) }
    }

    // MARK: Asking for one

    func testTheBestTitleWinsAndThenTheWords() {
        let exact = entry("Rank nullity"), longer = entry("Rank and nullity of a product"), words = entry("The kernel", "rank, nullity, basis")
        XCTAssertEqual(ShelfSearch.best(for: "rank nullity", in: [words, longer, exact]).map(\.id), [exact.id])
        XCTAssertEqual(ShelfSearch.best(for: "the rank and the nullity", in: [words, longer]).map(\.id), [longer.id])
        XCTAssertEqual(ShelfSearch.best(for: "nullity basis", in: [words, longer, exact]).map(\.id), [words.id])
        XCTAssertEqual(ShelfSearch.best(for: "weather", in: [words, longer, exact]), [])
    }

    func testEquallyGoodOnesAreAllReturned() {
        let boards = [entry("Rank and nullity", age: 10), entry("Rank nullity", age: 500), entry("Kernel", "rank nullity")]
        XCTAssertEqual(ShelfSearch.best(for: "Rank-Nullity", in: boards).map(\.id), boards.prefix(2).map(\.id))
    }

    func testTheSearchFindsWhateverFitsBest() {
        let boards = [
            entry("Rank-nullity theorem"), entry("Rank-nullity theorem", "twice"), entry("Dimension formula", "steps"), entry("Orthogonal projection"),
            entry("To be or not"), entry("Eigenvalues", "ring"),
        ]
        for text in [
            "rank and nullity", "the rank of the nullity", "proof of rank nullity", "the dimension formula", "a formula for the dimension", "project",
            "to be or not", "the", "eigen value", "my ring", "with steps",
        ] {
            let best = ShelfSearch.best(for: text, in: boards)
            XCTAssertEqual(best.filter { $0.matches(text) }, best, text)
            XCTAssertEqual(boards.filter { $0.matches(text) }.isEmpty, best.isEmpty, text)
        }
        XCTAssertEqual(ShelfSearch.best(for: "rank and nullity", in: boards).count, 2)
    }

    func testWholeWordsComeBeforeBeginningsAndThoseBeforeTheMiddleOfAWord() {
        let strings = entry("Strings"), node = entry("Fields", "a ring"), rings = entry("Rings and ideals"), ringed = entry("Ringed spaces")
        let steps = [[strings], [node, strings], [ringed, node, strings], [rings, ringed, node, strings]]
        for boards in steps { XCTAssertEqual(ShelfSearch.best(for: "ring", in: boards.reversed()).map(\.title), [boards[0].title]) }
        XCTAssertEqual(ShelfSearch.best(for: "eigen value", in: [entry("Eigenvalues")]).count, 1, "Two words for one that was heard")
    }

    func testATitleNeedsTheWholeWordWhenTheRequestMayBeAboutSomethingElse() {
        let boards = [entry("Orthogonal projection"), entry("Eigenvalues"), entry("Kernels", "a project")]
        XCTAssertEqual(ShelfSearch.titled("project", in: boards), [])
        XCTAssertEqual(ShelfSearch.titled("the orthogonal projections", in: boards), [boards[0]])
        XCTAssertEqual(ShelfSearch.titled("eigenvalue", in: boards), [boards[1]])
    }

    func testTheLastOneIsTheOneThatWasClosedLast() {
        func board(_ kind: String, age: TimeInterval) -> ShelfEntry {
            ShelfEntry(title: kind, kind: kind, date: Date(timeIntervalSince1970: 1_798_000_000 - age), lines: [])
        }
        let (new, chart, tree) = (board("flow", age: 1), board("chart", age: 2), board("tree", age: 3))
        let all = [new, chart, tree]
        func last(_ kind: String? = nil, open: [ShelfEntry] = [], closed: [ShelfEntry] = []) -> ShelfEntry? {
            ShelfSearch.last(kind: kind, in: all, open: open.map(\.id), closed: closed.map(\.id))
        }
        XCTAssertEqual(last(), new, "Nothing was closed since the start")
        XCTAssertEqual(last(closed: [new, tree, chart]), chart)
        XCTAssertEqual(last(open: [chart], closed: [new, tree, chart]), tree)
        XCTAssertEqual(last("flow", closed: [new, tree, chart]), new)
        XCTAssertEqual(last(closed: [tree, board("flow", age: 0)]), tree, "One that was deleted since does not count")
        XCTAssertEqual(last("chart", open: all), chart, "It is open, so that is the one")
        XCTAssertNil(last("timeline"))
    }

    // MARK: Too many

    func testTheOldestGoesFirstAndAPinnedOneLast() {
        let pinned = entry("Old and pinned", age: 900, isPinned: true)
        let boards = [entry("a", age: 1), entry("b", age: 800), entry("c", age: 2), pinned]
        XCTAssertEqual(ShelfEntry.excess(in: boards, over: 4, sparing: boards[0].id), [])
        XCTAssertEqual(ShelfEntry.excess(in: boards, over: 3, sparing: boards[0].id), [boards[1].id])
        XCTAssertEqual(ShelfEntry.excess(in: boards, over: 1, sparing: boards[0].id), [boards[1].id, boards[2].id, pinned.id])
        let allPinned = [entry("new", age: 0), entry("p", age: 5, isPinned: true), entry("q", age: 9, isPinned: true)]
        XCTAssertEqual(ShelfEntry.excess(in: allPinned, over: 2, sparing: allPinned[0].id), [allPinned[2].id], "The new one is not lost")
    }

    // MARK: Names of files

    private let utc = TimeZone(identifier: "UTC") ?? .current

    private func name(_ title: String, _ number: Int = 1, as type: String = "png") -> String {
        ShelfFile.name(title: title, date: Date(timeIntervalSince1970: 1_798_000_000), type: type, number: number, timeZone: utc)
    }

    func testANameIsTheDateAndTheTitle() {
        XCTAssertEqual(name("Rank and nullity"), "2026-12-23 Rank and nullity.png")
        XCTAssertEqual(name("Rank and nullity", 2, as: "pdf"), "2026-12-23 Rank and nullity 2.pdf")
        XCTAssertEqual(name("  "), "2026-12-23 Board.png")
        XCTAssertEqual(name("///"), "2026-12-23 Board.png")
    }

    func testSignsThatFilesDoNotAllowAreLeftOut() {
        XCTAssertEqual(name("A/B: what is \"C\\D\"?"), "2026-12-23 A B what is C D.png")
        XCTAssertEqual(name("Line\nbreak\u{0}\tand <tags> | *"), "2026-12-23 Line break and tags.png")
        XCTAssertEqual(name("Trees 🌳 and 👩‍👩‍👧"), "2026-12-23 Trees 🌳 and 👩‍👩‍👧.png")
    }

    func testALongTitleStillGivesAValidName() {
        for title in [String(repeating: "a", count: 300), String(repeating: "👩‍👩‍👧", count: 300), String(repeating: "word ", count: 100), "a" + String(repeating: "\u{301}", count: 400)] {
            let name = name(title, 1234)
            XCTAssertLessThanOrEqual(name.utf8.count, 255)
            XCTAssertTrue(name.hasPrefix("2026-12-23 "))
            XCTAssertTrue(name.hasSuffix(" 1234.png"), name)
            XCTAssertFalse(name.contains("  "), name)
        }
    }
}
