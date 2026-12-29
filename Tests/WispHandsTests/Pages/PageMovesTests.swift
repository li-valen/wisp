import XCTest
@testable import WispHands
@testable import WispHandsCore

/// What Wisp does in a page itself, in real engines: WebKit beside the page's own code and apart from it, and a Chrome of the test's own with `WISP_OWN_CHROME=1`.
@MainActor
final class PageMovesTests: XCTestCase {
    private func inEach(_ test: (any PageEngine, String) async throws -> Void) async throws {
        for isApart in [false, true] {
            let window = try await PageWindow.showing(PageMovesPage.html)
            try await test(WebKitEngine(window: window, isApart: isApart), "WebKit, apart: \(isApart)")
        }
        guard ChromeEngine.isWanted else { return }
        let chrome = try await ChromeEngine(PageMovesPage.html)
        defer { chrome.close() }
        try await test(chrome, "Chrome")
    }

    // MARK: - Clicks

    func testAButtonGetsAllThatAMouseSetsOff() async throws {
        try await inEach { page, engine in
            let answer = try await page.does(.press(twice: false), .button, "Add to cart")
            XCTAssertEqual(answer?.state, .done, engine)
            XCTAssertNotEqual(answer?.before, answer?.after, engine)
            var log = try await page.log
            XCTAssertEqual(log, "add", engine)
            let menu = try await page.state(.press(twice: false), .button, "Menu")
            log = try await page.log
            XCTAssertEqual(menu, .done, engine)
            XCTAssertEqual(log, "pointer:mouse0", engine)
        }
    }

    func testAPageThatWantsARealClickShowsNoChange() async throws {
        try await inEach { page, engine in
            _ = try await page.state(.focus, .button, "Only by hand")
            let answer = try await page.does(.press(twice: false), .button, "Only by hand")
            XCTAssertEqual(answer?.state, .done, engine)
            XCTAssertEqual(answer?.before, answer?.after, engine)
            let log = try await page.log
            XCTAssertEqual(log, "", engine)
        }
    }

    func testByItsPlaceItFindsWhatAccessibilityMeans() async throws {
        try await inEach { page, engine in
            let add = try await page.state(.press(twice: false), .button, "Add to cart", at: page.place(of: "add"))
            XCTAssertEqual(add, .done, engine)
            let news = try await page.state(.press(twice: false), .checkbox, "Send me news", at: page.place(of: "news"))
            XCTAssertEqual(news, .done, engine)
            let isOn = try await page.say("$('news').checked"), log = try await page.log
            XCTAssertEqual(isOn, "true", engine)
            XCTAssertEqual(log, "add news:click news:change", engine)
            // It lies elsewhere by now, and nothing else is called that.
            let moved = try await page.state(.press(twice: false), .button, "Add to cart", at: .place(x: 0.9, y: 0.9))
            let another = try await page.state(.press(twice: false), .button, "Pay now", at: page.place(of: "add"))
            let below = try await page.state(.press(twice: false), .button, "Below", at: page.place(of: "under"))
            XCTAssertEqual([moved, another, below], [.done, .missing, .covered], engine)
        }
    }

    func testShadowAndFrame() async throws {
        try await inEach { page, engine in
            for name in ["In the shadow", "In the frame"] {
                let state = try await page.state(.press(twice: false), .button, name)
                XCTAssertEqual(state, .done, "\(name), \(engine)")
            }
            let log = try await page.log
            XCTAssertEqual(log, "shadow frame", engine)
            let field = try await page.state(.fill([.words("deep")], replaces: true), .field, "Deep field")
            let value = try await page.say("$('host').shadowRoot.querySelector('input').value")
            XCTAssertEqual(field, .done, engine)
            XCTAssertEqual(value, "deep", engine)
        }
    }

    func testWhatIsLeftAlone() async throws {
        try await inEach { page, engine in
            let dimmed = try await page.state(.press(twice: false), .button, "Buy now"), mail = try await page.state(.press(twice: false), .link, "Mail us")
            let tab = try await page.state(.press(twice: false), .link, "New tab"), file = try await page.state(.press(twice: false), .button, "Upload")
            let menu = try await page.state(.press(twice: false), .popup, "Size"), read = try await page.state(.fill([.words("a")], replaces: true), .field, "Read only")
            XCTAssertEqual([dimmed, mail, tab, file, menu, read], [.dimmed, .outside, .newTab, .file, .menu, .dimmed], engine)
            let spot = try await page.place(of: "secret")
            for act in [PageDeed.Act.press(twice: false), .fill([.words("a")], replaces: true), .key(name: "a", code: 65, withShift: false), .selectAll] {
                let state = try await page.state(act, .password, "", at: spot)
                XCTAssertEqual(state, .password, engine)
            }
            let log = try await page.log, secret = try await page.say("$('secret').value")
            XCTAssertEqual([log, secret], ["", "hidden"], engine)
        }
    }

    func testAnotherPageDoesNothing() async throws {
        try await inEach { page, engine in
            let path = try await page.path(to: "Add to cart")
            for other in [page.address + "?id=2", page.address + "#there", "https://bank.example/"] {
                let text = try await page.answer(PageDeed(.press(twice: false), called: "Add to cart").call(PageMoves.source, at: .path(path), in: other))
                XCTAssertEqual(text, PageMoves.otherPage, engine)
            }
            let log = try await page.log
            XCTAssertEqual(log, "", engine)
        }
    }

    func testARiddleForHumansStopsEverything() async throws {
        try await inEach { page, engine in
            _ = try await page.say("(() => { const f = document.createElement('iframe'); f.src = 'about:blank?https://www.google.com/recaptcha/api2/bframe'; f.style = 'position:fixed;top:0;left:500px;width:400px;height:500px'; document.body.append(f) })()")
            let state = try await page.state(.press(twice: false), .button, "Add to cart", at: page.place(of: "add"))
            XCTAssertEqual(state, .human, engine)
        }
    }

    // MARK: - Text

    func testFieldsHearOfItAsOfTyping() async throws {
        try await inEach { page, engine in
            let plain = try await page.state(.fill([.words("Ann Ö")], replaces: true), .field, "Name")
            var log = try await page.log
            XCTAssertEqual(plain, .done, engine)
            XCTAssertEqual(log.components(separatedBy: " ").filter { $0 != "plain:keydown" && $0 != "plain:keyup" }, ["plain:focus", "plain:focusin", "plain:beforeinput", "plain:input", "plain:change"], engine)
            let controlled = try await page.state(.fill([.words("Rome")], replaces: true), .field, "City")
            log = try await page.log
            XCTAssertEqual(controlled, .done, engine)
            XCTAssertEqual(log.components(separatedBy: " ").last, "controlled=Rome", engine)
            let fixed = try await page.state(.fill([.words("new")], replaces: true), .field, "Fixed")
            XCTAssertEqual(fixed, .notTaken, engine)
            let values = try await page.say("$('plain').value + '|' + $('controlled').value + '|' + $('fixed').value")
            XCTAssertEqual(values, "Ann Ö|Rome|stays", engine)
            _ = try await page.state(.fill([], replaces: true), .field, "Name")
            let empty = try await page.say("$('plain').value")
            XCTAssertEqual(empty, "", engine)
        }
    }

    func testLongerTextsAndLines() async throws {
        try await inEach { page, engine in
            _ = try await page.state(.fill([.words("one"), .enter, .words("two")], replaces: false), .area, "Notes")
            _ = try await page.state(.fill([.words(" more")], replaces: false), .area, "Notes")
            var value = try await page.say("$('area').value")
            XCTAssertEqual(value, "one\ntwo more", engine)
            _ = try await page.say("(() => { window.isChat = true; $('area').value = '' })()")
            _ = try await page.state(.fill([.words("a"), .line(withOption: false), .words("b"), .enter], replaces: false), .area, "Notes")
            value = try await page.log
            XCTAssertEqual(value, "sent:a\nb", engine)
            let editor = try await page.state(.fill([.words("Dear all,"), .enter, .words("bye")], replaces: false), .area, "Message")
            value = try await page.say("$('editor').innerText.split('\\n').filter(x => x).join('/')")
            XCTAssertEqual(editor, .done, engine)
            XCTAssertEqual(value, "Dear all,/bye", engine)
        }
    }

    /// It takes the text a moment later, and would have it twice if somebody helped.
    func testAnEditorThatDoesItItself() async throws {
        try await inEach { page, engine in
            let state = try await page.state(.fill([.words("once")], replaces: false), .area, "Own editor")
            XCTAssertEqual(state, .later, engine)
            var holds: PageAnswer.State?
            for _ in 0..<20 where holds != .done {
                try await Task.sleep(for: .milliseconds(20))
                holds = try await page.state(.holds("once"), .area, "Own editor")
            }
            let value = try await page.say("$('own').textContent")
            XCTAssertEqual(holds, .done, engine)
            XCTAssertEqual(value, "once", engine)
        }
    }

    func testReturnHandsInAForm() async throws {
        try await inEach { page, engine in
            _ = try await page.state(.fill([.words("red shoes"), .enter], replaces: true), .search, "Search")
            var log = try await page.log
            XCTAssertEqual(log, "submit:red shoes", engine)
            _ = try await page.state(.key(name: "Enter", code: 13, withShift: false), .search, "", at: .focus)
            log = try await page.log
            XCTAssertEqual(log, "submit:red shoes", engine)
        }
    }

    func testADateHasToBeOne() async throws {
        try await inEach { page, engine in
            let wrong = try await page.state(.fill([.words("3 March")], replaces: true), .field, "Day"), right = try await page.state(.fill([.words("2027-03-03")], replaces: true), .field, "Day")
            let value = try await page.say("$('day').value")
            XCTAssertEqual([wrong, right], [.format, .done], engine)
            XCTAssertEqual(value, "2027-03-03", engine)
        }
    }

    // MARK: - Lists and the wheel

    func testChoosing() async throws {
        try await inEach { page, engine in
            let large = try await page.state(.choose("large"), .popup, "Size"), log = try await page.log
            let middle = try await page.state(.choose("Middle"), .popup, "Size"), none = try await page.state(.choose("Huge"), .popup, "Size")
            let value = try await page.say("$('size').value")
            XCTAssertEqual([large, middle, none], [.done, .dimmed, .noOption], engine)
            XCTAssertEqual([log, value], ["size:input size:change", "l"], engine)
        }
    }

    func testScrolling() async throws {
        try await inEach { page, engine in
            _ = try await page.say("$('box').scrollIntoView()")
            let box = try await page.does(.scroll(right: 0, down: 300), at: page.place(of: "box"))
            let end = try await page.does(.scroll(right: 0, down: 5_000), at: page.place(of: "box"))
            let inside = try await page.say("$('box').scrollTop")
            XCTAssertEqual([box?.more, end?.more, inside], ["300", "600", "900"], engine)
        }
    }

    func testScriptsThatFit() {
        for source in [PageMoves.source, TabEyes.source] { XCTAssertFalse(source.contains("\\u{") || source.contains("innerHTML"), "nothing goes into a page as code") }
    }
}
