import XCTest
@testable import WispHandsCore

/// Which sentences are done at once, without Claude. The lists are those of Freefall's `tests/test_instant.py` and `test_instant_shortcuts.py`,
/// as far as they are about scrolling, tabs, keys, clicking and stopping, and what people say besides.
final class InstantWordsTests: XCTestCase {
    private func expect(
        _ cases: [(String, InstantWish)], file: StaticString = #filePath, line: UInt = #line
    ) {
        for (sentence, wish) in cases { XCTAssertEqual(InstantWords.wish(in: sentence), wish, sentence, file: file, line: line) }
    }

    private func keys(_ chord: String) -> KeyChord { KeyChord(parsing: chord)! }

    // MARK: - Scrolling

    func testScrolling() {
        expect([
            ("scroll down", .scroll(.down, .steps(5))), ("Scroll up 5", .scroll(.up, .steps(5))), ("scroll down by 8", .scroll(.down, .steps(8))),
            ("Scroll down by eight.", .scroll(.down, .steps(8))), ("scroll down by 2 notches", .scroll(.down, .steps(2))),
            ("scroll down a bit", .scroll(.down, .steps(2))), ("scroll up a lot", .scroll(.up, .steps(12))),
            ("please scroll down.", .scroll(.down, .steps(5))), ("Can you scroll down a little bit, please?", .scroll(.down, .steps(2))),
            ("scroll down more", .scroll(.down, .steps(5))), ("Scroll a bit further down", .scroll(.down, .steps(2))),
            ("scroll down three times", .scroll(.down, .steps(15))), ("scroll down 10 lines", .scroll(.down, .steps(2))),
            ("scroll right", .scroll(.right, .steps(5))), ("scroll to the left a bit", .scroll(.left, .steps(2))),
            ("Down a bit", .scroll(.down, .steps(2))), ("Go up a little", .scroll(.up, .steps(2))), ("Down two.", .scroll(.down, .steps(2))),
            ("scroll down just a bit", .scroll(.down, .steps(2))), ("scroll the page down", .scroll(.down, .steps(5))),
            ("Scroll this page up a bit", .scroll(.up, .steps(2))), ("scroll back up a bit", .scroll(.up, .steps(2))),
            ("scroll down a few lines", .scroll(.down, .steps(2))), ("go a bit to the right", .scroll(.right, .steps(2))),
        ])
    }

    /// What they have read ahead of, or want more of: as far as the last time.
    func testScrollingBackAndAgain() {
        for sentence in ["scroll back up", "Scroll up again", "Please scroll back up again.", "scroll up once more"] {
            XCTAssertEqual(InstantWords.wish(in: sentence), .again(.towards(.up)), sentence)
        }
        for sentence in ["scroll back down", "Scroll down again.", "Scroll the page down again", "scroll down one more time"] {
            XCTAssertEqual(InstantWords.wish(in: sentence), .again(.towards(.down)), sentence)
        }
    }

    /// Nobody says where, so it is down, and "up" may still come.
    func testScrollingWithoutADirection() {
        expect([("Scroll a bit", .scroll(.down, .steps(2))), ("scroll half a page", .scroll(.down, .pages(0.5))), ("scroll a lot", .scroll(.down, .steps(12)))])
        XCTAssertFalse(InstantWords.isComplete("scroll a bit"))
    }

    func testScrollingByPages() {
        expect([
            ("Scroll down a full page", .scroll(.down, .pages(1))), ("scroll down a page", .scroll(.down, .pages(1))),
            ("scroll up one whole screen", .scroll(.up, .pages(1))), ("scroll down 2 pages", .scroll(.down, .pages(2))),
            ("scroll down three pages", .scroll(.down, .pages(3))), ("scroll up half a page", .scroll(.up, .pages(0.5))),
            ("Half a page up", .scroll(.up, .pages(0.5))), ("page down", .scroll(.down, .pages(1))), ("Page up.", .scroll(.up, .pages(1))),
            ("Two pages down, please", .scroll(.down, .pages(2))), ("go down a page", .scroll(.down, .pages(1))),
            ("scroll down another page", .scroll(.down, .pages(1))), ("scroll another page down", .scroll(.down, .pages(1))),
            ("page down twice", .scroll(.down, .pages(2))), ("Page up three times", .scroll(.up, .pages(3))), ("page down again", .scroll(.down, .pages(1))),
            ("scroll down a couple of pages", .scroll(.down, .pages(2))),
        ])
    }

    func testAllTheWay() {
        for sentence in [
            "To the top", "scroll to the top", "Go back to the very top of the page.", "scroll all the way up", "back to the top", "Scroll up to the top", "scroll to top", "Back to top",
            "go to top", "scroll up all the way", "scroll to the beginning", "scroll the page to the top", "go to the start of this document",
        ] {
            XCTAssertEqual(InstantWords.wish(in: sentence), .scroll(.up, .allTheWay), sentence)
        }
        for sentence in [
            "to the bottom", "Go to the bottom of this page", "scroll all the way down to the bottom", "Scroll all the way down", "scroll down all the way",
            "Scroll to the end", "scroll to the very end", "jump to the end", "go to the end of the page", "scroll to the bottom of page",
        ] {
            XCTAssertEqual(InstantWords.wish(in: sentence), .scroll(.down, .allTheWay), sentence)
        }
        XCTAssertEqual(InstantWords.wish(in: "scroll all the way to the right"), .scroll(.right, .allTheWay))
    }

    // MARK: - Keys

    func testTabsAndZoom() {
        expect([
            ("next tab", .key(keys("control+tab"))), ("go to the previous tab", .key(keys("control+shift+tab"))),
            ("Switch to the next tab", .key(keys("control+tab"))), ("prev tab", .key(keys("control+shift+tab"))),
            ("zoom in", .key(keys("cmd+="))), ("zoom out", .key(keys("cmd+-"))), ("Zoom in a bit", .key(keys("cmd+="))),
            ("zoom out a lot", .key(keys("cmd+-"), times: 3)), ("zoom in twice", .key(keys("cmd+="), times: 2)),
            ("next tab twice", .key(keys("control+tab"), times: 2)), ("go to the previous tab three times", .key(keys("control+shift+tab"), times: 3)),
            ("next tab again", .key(keys("control+tab"))), ("zoom in again", .key(keys("cmd+="))),
        ])
    }

    func testPressingKeys() {
        expect([
            ("press cmd+t", .key(keys("cmd+t"))), ("press\tcmd+t", .key(keys("cmd+t"))), ("press\u{A0}cmd+t", .key(keys("cmd+t"))),
            ("press command shift t", .key(keys("cmd+shift+t"))), ("Press Command-Shift-T.", .key(keys("cmd+shift+t"))),
            ("press ⌘⇧T", .key(keys("cmd+shift+t"))), ("press return", .key(keys("return"))), ("press the return key", .key(keys("return"))),
            ("press the ctrl+t keys please", .key(keys("ctrl+t"))), ("press ctrl     t", .key(keys("ctrl+t"))),
            ("Press command and T", .key(keys("cmd+t"))), ("press command plus T", .key(keys("cmd+t"))), ("press command plus", .key(keys("cmd++"))),
            ("Press Command + Shift + T", .key(keys("cmd+shift+t"))), ("press cmd +", .key(keys("cmd++"))),
            ("press command comma", .key(keys("cmd+,"))), ("press cmd+,", .key(keys("cmd+,"))), ("press escape", .key(keys("escape"))),
            ("press page down", .key(keys("pagedown"))), ("press the down arrow", .key(keys("down"))), ("press the space bar", .key(keys("space"))),
            ("press F5", .key(keys("f5"))), ("press command one", .key(keys("cmd+1"))), ("hit enter", .key(keys("return"))),
            // How a letter alone is mostly written down.
            ("Press Command Tea", .key(keys("cmd+t"))), ("press command see", .key(keys("cmd+c"))),
        ])
    }

    func testTheShortcutsOfABrowser() {
        let phrases: [(String, [String])] = [
            ("cmd+f", [
                "Open the find bar.", "find", "Find on this page", "search this page", "show find", "Abre la barra de búsqueda",
                "abre la barra de busqueda", "buscar en esta página",
            ]),
            ("cmd+[", ["Go back", "back", "go back a page", "go back one page", "Atrás", "atras", "volver atrás", "A\u{74}ra\u{301}s"]),
            ("cmd+]", ["go forward", "adelante"]),
            ("cmd+r", ["Reload the page", "refresh", "reload", "Recarga la página", "actualizar"]),
            ("cmd+t", ["New tab", "open a new tab", "Nueva pestaña", "abre una nueva pestana"]),
        ]
        for (chord, sentences) in phrases {
            for sentence in sentences { XCTAssertEqual(InstantWords.wish(in: sentence), .browserKey(keys(chord)), sentence) }
        }
        // This one means the same everywhere.
        for sentence in ["undo", "Undo that, please", "Deshacer", "undo again"] { XCTAssertEqual(InstantWords.wish(in: sentence), .key(keys("cmd+z")), sentence) }
        // Alone it can be about a mail. Whoever has just gone back means the page.
        XCTAssertEqual(InstantWords.wish(in: "Forward"), .again(.forward))
        XCTAssertFalse(InstantWords.isComplete("forward"), "It can go on with a name")
    }

    // MARK: - Clicking

    func testClicking() {
        expect([
            ("click", .click(.single)), ("Click here.", .click(.single)), ("click on this", .click(.single)), ("double click", .click(.double)),
            ("double\tclick", .click(.double)), ("double  click", .click(.double)), ("double \u{A0} click", .click(.double)),
            ("right-click here", .click(.right)), ("right\u{A0}click", .click(.right)), ("right\u{2003}click", .click(.right)),
        ])
        // Mostly the thing under the pointer, but maybe the one that Wisp has just shown.
        for sentence in ["click it", "Click on that", "click there"] {
            XCTAssertEqual(InstantWords.wish(in: sentence), .click(.single, mayMeanShown: true), sentence)
        }
    }

    // MARK: - Again

    func testAgain() {
        for sentence in ["again", "Once more", "one more time", "keep going", "another one", "another", "And again, please.", "Do that again", "Once again"] {
            XCTAssertEqual(InstantWords.wish(in: sentence), .again(.same), sentence)
        }
        for sentence in ["more", "keep scrolling", "scroll more", "Some more", "scroll some more", "scroll further"] { XCTAssertEqual(InstantWords.wish(in: sentence), .again(.more), sentence) }
        for sentence in ["a little more", "a bit more", "a tiny bit more", "little more", "scroll a bit more", "a bit further"] {
            XCTAssertEqual(InstantWords.wish(in: sentence), .again(.aLittle), sentence)
        }
        for sentence in ["Another page, please", "one more page", "next page", "another screen"] {
            XCTAssertEqual(InstantWords.wish(in: sentence), .again(.page), sentence)
        }
    }

    // MARK: - Stopping

    func testStopping() {
        for sentence in [
            "Stop", "stop it", "Stop now!", "stop, stop", "Stop stop stop", "cancel", "Cancel that.", "never mind", "Nevermind", "Okay, stop please",
            "Wisp, stop", "abort", "halt", "freeze", "arrête", "Arrete", "Annule", "para", "Stopp!", "abbrechen", "hör auf", "توقف", "停止", "やめて", "멈춰",
            "стоп", "रुको", "No, stop", "Wait, stop!", "No, please stop", "Oh, never mind", "stop talking", "Stop speaking now", "Stop scrolling", "Be quiet",
            "Quiet, please", "please be quiet", "shut up", "Enough", "That's enough", "Cancel this", "stop, stop talking", "Stop it now for me", "stop writing", "Stop typing",
        ] {
            XCTAssertEqual(InstantWords.wish(in: sentence), .stop, sentence)
        }
        for sentence in [
            "stop the music", "How do I stop this?", "stop hints first", "cancel my order", "don't stop", "stop sharing my screen", "no", "wait",
            "No, scroll down", "wait, next tab", "stop talking about the kernel", "quiet mode", "enough about that", "is that enough", "cancel this order",
        ] {
            XCTAssertNil(InstantWords.wish(in: sentence), sentence)
        }
    }

    // MARK: - For Claude

    func testEverythingElseIsForClaude() {
        for sentence in [
            // Freefall's.
            "find the cheapest flight to Lisbon", "open settings and turn on dark mode", "open the file in Preview", "type a reply to Anna",
            "type thanks, see you then", "press the blue button", "scroll down and click buy", "scroll down 500", "click the Send button", "", "   ", "type",
            "open", "scroll down, please continue", "scroll down 40 pages", "scroll down a page and click the link", "go to the next page of results",
            "another tab", "find Jev on this page", "go back to the inbox", "go back and close it", "undo the last three edits",
            "forward this to Anna", "reload the app", "new tab with gmail", "\"undo\"", "search 'this page'", "“go back”", "¿Puedes volver atrás?",
            "busca Jev en esta página", "¡Deshaz eso!",
            // Ours.
            "click on save", "scroll to the comments", "scroll down to the comments", "Scroll", "scroll down by", "scroll down by a", "go down", "move up",
            "down", "up", "press", "press command", "press save", "press command and save it", "press the button", "press o k", "press t and then return",
            "zoom in on the chart", "zoom", "next", "tab", "click on", "click and drag", "to the", "the top", "go to the top of my to-do list",
            "page", "page down the PDF", "more about the kernel", "again but slower", "What does scroll down do?", "Back?", "scroll down a time",
            "How do I go back?", "What is a page up?", "double", "right", "right click menu",
            // Answers to "The left one or the right one?" and the like.
            "the right one", "The left one.", "the left one please", "right one", "left one", "okay the right one", "one left", "two left", "the right two",
            "go to the right one", "to the right one", "move to the left one", "left 2", "two down", "one up", "the left", "a bit to the left", "slightly right",
            // This can be about what Wisp explains.
            "go back to the beginning", "go to the end", "back to the start", "scroll 5",
        ] {
            XCTAssertNil(InstantWords.wish(in: sentence), sentence)
        }
    }

    // MARK: - In the middle of a task

    /// Whatever has a word in it that means something else ends the task, so in doubt it is no.
    func testWhatLeavesATaskAlone() {
        for sentence in ["Um.", "Okay, thanks.", "Yes, go on!", "Uh, keep going", "Thank you.", "mhm", "Go ahead, please"] { XCTAssertTrue(InstantWords.leavesTaskAlone(sentence), sentence) }
        for sentence in ["Okay?", "Go on with the second one", "Good, now stop", "No", "Wait", "That is wrong", "Right click"] {
            XCTAssertFalse(InstantWords.leavesTaskAlone(sentence), sentence)
        }
    }

    // MARK: - Heard sooner

    /// Nothing can follow these that would make them something else, so nobody has to wait long for more words.
    func testWhichSentencesNeedNoMoreWords() {
        for sentence in ["scroll down", "Page down.", "next tab", "zoom in", "again", "stop", "a little more", "to the top"] {
            XCTAssertTrue(InstantWords.isComplete(sentence), sentence)
        }
        for sentence in ["go back", "find", "undo", "click", "press command t", "press command", "scroll", "What is this?", ""] {
            XCTAssertFalse(InstantWords.isComplete(sentence), sentence)
        }
    }

    // MARK: - Time

    func testItTakesNoTime() {
        let sentences = [
            "Can you explain the second line again, but slower and with an example from the lecture notes?", "scroll down", "press command shift t",
            "go back to the inbox and open the mail from Anna", "What does this button do?",
        ]
        let rounds = 50
        for sentence in sentences { _ = InstantWords.wish(in: sentence) }
        let time = ContinuousClock().measure {
            for _ in 0 ..< rounds { for sentence in sentences { _ = (InstantWords.wish(in: sentence), InstantWords.mayBecomeWish(sentence)) } }
        }
        let each = time / (rounds * sentences.count)
        print("Read in \(each)")
        XCTAssertLessThan(each, .milliseconds(1))
    }
}
