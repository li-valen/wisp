import CoreGraphics
import XCTest
@testable import WispCore

/// Which words a mark goes to when Claude read a place wrong.
final class WordAimTests: XCTestCase {
    /// Letters are 7 points wide here, and lines 24 points apart.
    private func line(_ text: String, x: CGFloat = 100, y: CGFloat) -> [ReadWord] {
        text.split(separator: " ").reduce(into: [ReadWord]()) { words, word in
            words.append(ReadWord(String(word), CGRect(x: (words.last?.frame.maxX ?? x - 7) + 7, y: y, width: CGFloat(word.count) * 7, height: 16)))
        }
    }

    private func page(_ lines: [[ReadWord]]) -> ReadPage { ReadPage(size: CGSize(width: 1600, height: 1000), lines: lines) }

    private lazy var article = page([
        line("When a tardigrade dries out it curls into a ball, called a tun, and its", y: 200),
        line("metabolism drops to less than 0.01 percent of normal. In this state it", y: 224),
        line("can last for decades. For 10 days groups of them were exposed to space, and", y: 248),
        line("many produced healthy embryos.", y: 272),
    ])

    private func place(of words: String, in page: ReadPage) throws -> CGRect {
        let wanted = words.split(separator: " ").map(String.init)
        for line in page.lines {
            for start in line.indices where line.dropFirst(start).prefix(wanted.count).map(\.text) == wanted { return line[start ..< start + wanted.count].map { $0 }.frame }
        }
        return try XCTUnwrap(nil, words)
    }

    private func aimed(_ from: String, _ sentence: String, isHighlighter: Bool = true, in page: ReadPage? = nil) throws -> String? {
        let page = page ?? article
        return WordAim(page).text(for: try place(of: from, in: page), saying: sentence, isHighlighter: isHighlighter).map { page.words(in: $0).map(\.text).joined(separator: " ") }
    }

    func testAMarkGoesToTheWordsThatAreSaidWithIt() throws {
        for isHighlighter in [true, false] {
            XCTAssertEqual(try aimed("drops to less", "A tun is the ball a tardigrade curls into when it dries out.", isHighlighter: isHighlighter), "tardigrade dries out it curls into a ball,")
        }
        let days = try XCTUnwrap(try aimed("less than 0.01 percent", "For ten days they were exposed to the vacuum of space."))
        XCTAssertTrue(days.contains("10 days groups") && days.contains("exposed"), days)
    }

    func testInDoubtNothingMoves() throws {
        XCTAssertNil(try aimed("less than 0.01 percent", "It drops below 0.01 percent then."), "It is there")
        XCTAssertNil(try aimed("drops to less", "This is the part that matters most."), "Nothing of that is there")
        XCTAssertNil(try aimed("drops to less", "They curl up."), "One word is not enough")
        let short = page([line("Easy 35 minutes and serves 4 people if the oven is hot", y: 200)])
        XCTAssertNil(try aimed("35 minutes", "It takes thirty-five minutes and has four stars.", in: short), "It is on them, and one more word is no reason")
        XCTAssertNil(WordAim(article).text(for: CGRect(x: 1200, y: 224, width: 60, height: 16), saying: "A tardigrade dries out and curls into a ball.", isHighlighter: false), "far from the text")
        let list = page([line("Tardigrade", y: 200), line("Dries out, curls into a ball", y: 224), line("Something else", y: 248)])
        XCTAssertNil(try aimed("Something else", "A tardigrade dries out and curls into a ball.", in: list), "Rows of a list are no text")
    }

    /// "healthy embryos" was highlighted far to the right of the end of its line.
    func testAHighlighterOverNothingLooksForItsWords() throws {
        let page = page([line("When a tardigrade dries out it curls into a ball and stays", y: 200), line("alive for a long time, and many produced healthy embryos.", y: 224)])
        let empty = CGRect(x: 700, y: 222, width: 160, height: 20)
        let found = try XCTUnwrap(WordAim(page).text(for: empty, saying: "Many also went on to produce healthy embryos.", isHighlighter: true))
        XCTAssertTrue(page.words(in: found).map(\.text).joined(separator: " ").contains("produced healthy embryos."))
        XCTAssertNil(WordAim(page).text(for: empty, saying: "Many also went on to produce healthy embryos.", isHighlighter: false), "A ring there can be about a picture")
    }

    /// "and" was marked, and "salt" beside it was said.
    func testAMarkOnALittleWordGoesToTheOneBesideIt() throws {
        let page = page([line("Finish with lemon juice and salt.", y: 200), line("It is free all day for 950, but it has no parking.", y: 224)])
        func aimed(_ word: String, _ sentence: String) throws -> String? {
            WordAim(page).neighbor(for: try place(of: word, in: page), saying: sentence).map { page.words(in: $0).map(\.text).joined(separator: " ") }
        }
        XCTAssertEqual(try aimed("and", "The method also uses salt, so check you have some."), "salt.")
        XCTAssertEqual(try aimed("but", "It is 950 for the day."), "950, but", "A number belongs to the word after it")
        XCTAssertNil(try aimed("juice", "The method also uses salt."), "That means something itself")
        XCTAssertNil(try aimed("and", "Take it off the heat."))
    }

    func testNumbersAreTheSameInWordsAndInDigits() {
        XCTAssertEqual(MeantWords("twenty-three percent").all, MeantWords("23 percent").all)
        XCTAssertEqual(MeantWords("Five tries, forty euros").all, MeantWords("5 tries 40 euros").all)
        XCTAssertEqual(MeantWords("1,200").all, ["1200"])
        XCTAssertEqual(MeantWords("They were in it, and so are we.").all, [])
    }

    /// A tint that ran through "Streamly" in one row and through "Transfer" in another.
    func testAnAreaOverAListGoesToTheRowsThatAreMeant() throws {
        let rows = ["24 Dec GREENMART 41.20", "24 Dec STREAMLY PREMIUM 17.99", "24 Dec STREAMLY PREMIUM 17.99", "23 Dec Transfer from Noor A. 120.00", "22 Dec Tram ticket 3.40"]
        let page = page(rows.enumerated().map { line($0.element, y: 300 + CGFloat($0.offset) * 40) })
        let sent = CGRect(x: 90, y: 352, width: 400, height: 80), found = try XCTUnwrap(WordAim(page).rows(for: sent, saying: "twice. Streamly Premium charged you 17.99 twice."))
        XCTAssertEqual([found.minX, found.width], [90, 400])
        XCTAssertTrue(found.minY > 316 && found.minY < 340 && found.maxY > 396 && found.maxY < 420, "\(found)")
        XCTAssertNil(WordAim(page).rows(for: CGRect(x: 90, y: 330, width: 400, height: 76), saying: "Streamly Premium charged you 17.99 twice."), "It has both")
        XCTAssertNil(WordAim(page).rows(for: sent, saying: "These are the ones to look at."))
    }

    func testAMenuThatIsNamedGetsTheRing() throws {
        let page = page([line("Safari File Edit View History Window Help", x: 40, y: 8), line("Window seats are gone", y: 300)])
        let view = try place(of: "View", in: page), window = try place(of: "Window", in: page)
        XCTAssertEqual(WordAim(page).menu(for: view, saying: "Window menu It is under the Window menu."), window)
        XCTAssertNil(WordAim(page).menu(for: window, saying: "Window menu It is under the Window menu."))
        XCTAssertNil(WordAim(page).menu(for: view, saying: "Open the View menu and then Window."))
        XCTAssertNil(WordAim(page).menu(for: CGRect(x: 100, y: 300, width: 40, height: 16), saying: "The Window menu"))
    }
}
