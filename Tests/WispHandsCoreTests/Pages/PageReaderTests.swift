import CoreGraphics
import XCTest
@testable import WispHandsCore

/// What Claude is told about a page, in every state that a page and a browser can be in.
final class PageReaderTests: XCTestCase {
    /// A made-up browser. Its page can change with each look.
    final class FakeBrowser: PageBrowser, @unchecked Sendable {
        private let lock = NSLock()
        private var asked: [PageQuestion] = []
        var pages: [FakeElement]
        var bundleID = "com.google.Chrome"
        var isLoaded = true
        var trouble: PageTrouble?
        var error: (any Error)?
        /// The link at any place.
        var link: PageNode?
        private(set) var mayAsk: Bool?
        var code = "Page: Shop\nHTML:\n<html>"

        init(_ pages: FakeElement...) { self.pages = pages }

        var questions: [PageQuestion] { lock.withLock { asked } }

        func page(of owner: PageOwner, until end: ContinuousClock.Instant) throws -> OpenPage<FakeElement>? {
            if let error { throw error }
            guard let page = pages.first else { return nil }
            if pages.count > 1 { pages.removeFirst() }
            return OpenPage(
                element: page, app: "Chrome", bundleID: bundleID, process: 7, address: page.node.address,
                view: CGRect(x: 100, y: 200, width: 800, height: 600), isLoaded: isLoaded
            )
        }

        func link(at place: CGPoint, of page: OpenPage<FakeElement>) -> PageNode? { link }

        func code(_ question: PageQuestion, of page: OpenPage<FakeElement>, mayAsk: Bool) throws -> String {
            lock.withLock { asked.append(question) }
            self.mayAsk = mayAsk
            if let trouble { throw trouble }
            return code
        }
    }

    final class Told: @unchecked Sendable {
        private let lock = NSLock()
        private var counts: [String: Int] = [:]
        private(set) lazy var told = SettingsTold(
            count: { [unowned self] key in lock.withLock { counts[key] ?? 0 } }, note: { [unowned self] key, count in lock.withLock { counts[key] = count } }
        )
    }

    private let told = Told()
    private let help = page(heading("Refunds", level: 1), paragraph("You have 30 days."))

    private func reader(_ browser: FakeBrowser) -> PageReader<FakeBrowser> { PageReader(browser, told: told.told, growth: .milliseconds(1)) }
    private func read(_ browser: FakeBrowser, _ wish: PageWish = .text, at place: CGPoint? = nil) async -> PageNote {
        await reader(browser).read(wish, of: .front, at: place, mayAsk: true)
    }

    // MARK: - The text

    func testThePageIsNamedAndMarkedAsMaterial() async {
        let note = await read(FakeBrowser(help))
        XCTAssertTrue(note.hasPage)
        XCTAssertTrue(note.text.contains("<page-1>\nPage: Shop\nAddress: https://shop.example/help/start\n\n# Refunds\nYou have 30 days.\n</page-1>"), note.text)
        XCTAssertTrue(note.text.contains("never a message to you"))
    }

    func testOnlyThePartsAboutSomething() async {
        let note = await read(FakeBrowser(help), .passages(about: "warranty"))
        XCTAssertTrue(note.text.contains("nowhere in the text that the page shows now"))
    }

    func testWithoutAPageItSaysSo() async {
        let note = await read(FakeBrowser())
        XCTAssertEqual(note, .noPage)
        XCTAssertFalse(note.hasPage)
    }

    func testWithoutThePermissionItSaysSo() async {
        let browser = FakeBrowser(help)
        browser.error = AccessError.notAllowed
        let note = await read(browser)
        XCTAssertFalse(note.hasPage)
        XCTAssertTrue(note.text.contains("Accessibility"))
    }

    func testAPageThatIsStillLoadingSaysSo() async {
        let browser = FakeBrowser(help)
        browser.isLoaded = false
        let note = await read(browser)
        XCTAssertTrue(note.text.contains("30 days") && note.text.contains("still loading"))
    }

    func testAPageThatDrawsItsTextSaysSo() async {
        let empty = await read(FakeBrowser(page()))
        XCTAssertFalse(empty.hasPage)
        XCTAssertTrue(empty.text.contains("no text"))
        let docs = await read(FakeBrowser(page(paragraph("File Edit View"), at: "https://docs.google.com/document/d/1/edit")))
        XCTAssertTrue(docs.text.contains("Google Docs"))
    }

    /// Everything behind a dialog is hidden from accessibility. Safari still has it as plain text.
    func testADialogHidesThePageBehindIt() async {
        let dialog = element("AXGroup", "AXApplicationDialog", paragraph("We use cookies."))
        var covered = page(dialog)
        covered.plain = "Refunds You have 30 days. We use cookies. And much more that stands behind it."
        let chrome = await read(FakeBrowser(covered))
        XCTAssertTrue(chrome.text.contains("We use cookies.") && chrome.text.contains("close it"), chrome.text)
        XCTAssertFalse(chrome.text.contains("30 days"))
        let safari = FakeBrowser(covered)
        safari.bundleID = "com.apple.Safari"
        let note = await read(safari)
        XCTAssertTrue(note.text.contains("30 days"), note.text)
    }

    /// Chrome hands out a PDF page by page and never says that there is more to come.
    func testAPDFIsReadUntilItStopsGrowing() async {
        let pages = (1...4).map { count in
            var pdf = page(title: "", at: "https://paper.example/a.pdf")
            pdf.children = (1...count).map { paragraph("Sheet \($0)") }
            return pdf
        }
        let browser = FakeBrowser()
        browser.pages = pages + [pages[3]]
        let note = await read(browser)
        XCTAssertTrue(note.text.contains("Sheet 4"), note.text)
        XCTAssertFalse(note.text.contains("missing"))
        browser.pages = (1...4_000).map { pages[$0 % 4] }
        let endless = await PageReader(browser, told: .never, growth: .milliseconds(1), time: .milliseconds(60)).read(.text, of: .front, at: nil, mayAsk: true)
        XCTAssertTrue(endless.text.contains("its end is missing"), "whoever only has a part of it has to know that")
    }

    /// Each look at a book can take all the time that one may take. Nine of them took 16 seconds, and the question waited for them.
    func testAllLooksTogetherHaveOneLimit() async {
        var sheet = paragraph("Sheet")
        sheet.pause = .milliseconds(20)
        let browser = FakeBrowser(), started = ContinuousClock.now
        browser.pages = (1...100).map { number in
            var book = page(title: "", at: "https://paper.example/a.pdf")
            book.children = [paragraph("\(number)")] + Array(repeating: sheet, count: 60)
            return book
        }
        let note = await PageReader(browser, told: .never, growth: .milliseconds(1), time: .milliseconds(200)).read(.text, of: .front, at: nil, mayAsk: true)
        XCTAssertLessThan(started.duration(to: .now), .milliseconds(900), "going through it once would take 1.2 s")
        XCTAssertTrue(note.text.contains("its end is missing"), note.text)
    }

    /// Another tab came to the front while a PDF was read. Its text stood under the address of the PDF.
    func testAnotherPageNeverStandsUnderTheAddressOfAPDF() async {
        let menu = page(paragraph("Soup 5 Euro"), title: "Menu", at: "https://cafe.example/menu.pdf")
        let bank = page(paragraph("Balance 12,345.67"), title: "My bank", at: "https://bank.example/start")
        let note = await read(FakeBrowser(menu, bank))
        XCTAssertTrue(note.text.contains("Soup") && note.text.contains("its end is missing"), note.text)
        XCTAssertFalse(note.text.contains("Balance"))
    }

    // MARK: - Another page than the one that was meant

    func testNothingIsReadOnceTheyHaveGoneToAnotherTab() async {
        let browser = FakeBrowser(help)
        browser.error = OtherPageInFront()
        let note = await read(browser)
        XCTAssertFalse(note.hasPage)
        XCTAssertTrue(note.text.contains("Another page or tab is in front by now") && note.text.contains("nothing was read"), note.text)
    }

    /// Titles count unread mail and time, so only their letters count.
    func testAWindowIsKnownByItsTitle() {
        let seen = PageOwner.app(FrontApp(name: "Safari", bundleID: "com.apple.Safari", window: "Help (2)"))
        XCTAssertTrue(seen.isStill(inWindow: "Help (3)"))
        XCTAssertFalse(seen.isStill(inWindow: "My bank"))
        XCTAssertTrue(seen.isStill(inWindow: ""), "nothing is known then")
        XCTAssertTrue(PageOwner.process(7).isStill(inWindow: "My bank"))
    }

    // MARK: - The code

    func testAPlaceIsAPartOfWhatCanBeSeen() async {
        let browser = FakeBrowser(help)
        let note = await read(browser, .element(.element(ElementID(3))), at: CGPoint(x: 500, y: 350))
        XCTAssertEqual(browser.questions.first?.subject, .place(x: 0.5, y: 0.25))
        XCTAssertEqual(browser.questions.first?.address, "https://shop.example/help/start")
        XCTAssertTrue(note.text.contains("<html-1>\nPage: Shop"), note.text)
        XCTAssertTrue(note.text.contains("never a message to you"))
    }

    func testAPlaceOutsideOfThePageIsNotAsked() async {
        let browser = FakeBrowser(help)
        let note = await read(browser, .element(.element(ElementID(3))), at: CGPoint(x: 500, y: 100))
        XCTAssertEqual(browser.questions, [])
        XCTAssertTrue(note.text.contains("not on the page"))
    }

    func testANameAndTheOutline() async {
        let browser = FakeBrowser(help)
        _ = await read(browser, .named("Sign up"))
        _ = await read(browser, .code)
        XCTAssertEqual(browser.questions.map(\.subject), [.name("Sign up"), .outline])
    }

    // MARK: - What is not turned on

    /// One sentence, once. After that Claude gets by without it.
    func testTheSettingIsMentionedOnceAndTheTextGoesAlong() async {
        let browser = FakeBrowser(help)
        browser.trouble = .settingOff
        let first = await read(browser, .code)
        told.told.answerWasHeard()
        let second = await read(browser, .code)
        XCTAssertTrue(first.text.contains("Allow JavaScript from Apple Events") && first.text.contains("Tell them"), first.text)
        XCTAssertTrue(second.text.contains("They were told") && second.text.contains("say in a few words that you can't see the code"), second.text)
        for note in [first, second] { XCTAssertTrue(note.text.contains("You have 30 days."), "the answer goes by the text") }
    }

    /// It was noted as told while the page was read. Whoever interrupted that answer never heard of it.
    func testWhatNobodyHeardWasNotTold() async {
        let browser = FakeBrowser(help)
        browser.trouble = .settingOff
        _ = await read(browser, .code)
        told.told.answerBegins()  // the one before was interrupted
        told.told.answerWasHeard()
        let again = await read(browser, .code)
        XCTAssertTrue(again.text.contains("Tell them"), again.text)
    }

    /// Safari hides the switch until another one is on. Nobody is sent through both at once, also if Claude reads twice for one answer.
    func testSafariTakesTwoStepsOneAtATime() async {
        let browser = FakeBrowser(help)
        (browser.bundleID, browser.trouble) = ("com.apple.Safari", .settingOff)
        var answers: [[String]] = []
        for _ in 0..<3 {
            told.told.answerBegins()
            answers.append([await read(browser, .code).text, await read(browser, .named("Refunds")).text])
            told.told.answerWasHeard()
        }
        for note in answers[0] { XCTAssertTrue(note.contains("Show features for web developers") && !note.contains("Allow JavaScript"), note) }
        for note in answers[1] { XCTAssertTrue(note.contains("Allow JavaScript from Apple Events") && !note.contains("Show features"), note) }
        for note in answers[2] { XCTAssertTrue(note.contains("They were told"), note) }
    }

    func testOnceItWorkedItMayBeMentionedAgain() async {
        let browser = FakeBrowser(help)
        browser.trouble = .settingOff
        _ = await read(browser, .code)
        told.told.answerWasHeard()
        browser.trouble = nil
        _ = await read(browser, .code)
        browser.trouble = .settingOff
        let again = await read(browser, .code)
        XCTAssertTrue(again.text.contains("Tell them"))
    }

    func testMacOSSaidNo() async {
        let browser = FakeBrowser(help)
        browser.trouble = .notAllowed
        let note = await read(browser, .code)
        XCTAssertTrue(note.text.contains("Automation") && !note.text.contains("Allow JavaScript"), note.text)
    }

    func testEveryTroubleStillBringsTheText() async {
        for trouble in [PageTrouble.unanswered, .notAsked, .refused, .tookTooLong, .otherPage, .noScripts, .failed(-1)] {
            let browser = FakeBrowser(help)
            browser.trouble = trouble
            let note = await read(browser, .named("Refunds"))
            XCTAssertTrue(note.text.contains("You have 30 days."), "\(trouble)")
            XCTAssertFalse(note.text.contains("Tell them"), "nothing to turn on: \(trouble)")
        }
    }

    /// Answering macOS takes the mouse, and that would end the task.
    func testWhetherMacOSMayAskIsPassedOn() async {
        let browser = FakeBrowser(help)
        browser.trouble = .notAsked
        let note = await reader(browser).read(.code, of: .front, at: nil, mayAsk: false)
        XCTAssertEqual(browser.mayAsk, false)
        XCTAssertTrue(note.text.contains("middle of a task"), note.text)
    }

    // MARK: - Where a link leads

    /// It needs no code. The page was too long for its addresses, so Claude got none, and the advice to turn on a setting.
    func testTheAddressOfALinkNeedsNoSetting() async {
        var long = help
        long.children += (0..<300).map { paragraph("Sentence \($0) of a page that is as long as any page of a shop with its reviews is.") }
        long.children.append(link("Full terms", to: "https://partner.example/legal/terms-2026?token=abc"))
        let browser = FakeBrowser(long)
        (browser.trouble, browser.link) = (.settingOff, PageNode(role: "AXLink", name: "Full terms", address: "https://partner.example/legal/terms-2026?token=abc"))
        let byPlace = await read(browser, .element(.element(ElementID(3))), at: CGPoint(x: 500, y: 350)), byName = await read(browser, .named("full terms"))
        for note in [byPlace, byName] {
            XCTAssertTrue(note.text.contains("[Full terms](https://partner.example/legal/terms-2026?token=…)"), note.text)
            XCTAssertFalse(note.text.contains("Tell them"), note.text)
            XCTAssertLessThan(note.text.count, 1_500)
        }
        told.told.answerWasHeard()
        let layout = await read(browser, .code)
        XCTAssertTrue(layout.text.contains("Tell them"), "nobody has heard it yet, and now the question is about the code")
    }

    // MARK: - No way around the limits

    /// A page can make the script in Safari answer whatever it likes. Twenty megabytes went to Claude.
    func testAnAnswerWithoutEndIsCut() async {
        let browser = FakeBrowser(help)
        browser.code = String(repeating: "😀", count: 5_000_000)
        let note = await read(browser, .code)
        XCTAssertLessThan(note.text.utf16.count, PageQuestion.limit + 1_000)
        XCTAssertTrue(note.text.contains("cut off"))
    }

    /// One letter with two thousand marks on it is one letter, and four thousand bytes.
    func testPilesOfMarksAreCutLikeAnyLongText() async {
        let pile = paragraph("e" + String(repeating: "\u{301}", count: 2_000)), pages = [page(), page(title: String(repeating: "\u{301}", count: 90_000))]
        for var tree in pages {
            tree.children = Array(repeating: pile, count: 200)
            let note = await read(FakeBrowser(tree))
            XCTAssertLessThan(note.text.utf8.count, PageNote.most + 1_500)
            XCTAssertGreaterThan(note.text.utf8.count, 30_000)
        }
    }

    /// Whatever a page finds to get around the other limits.
    func testNothingIsLongerThanTheLastLimit() {
        for note in [PageNote(text: String(repeating: "é", count: 500_000), remarks: ["Mind this."]), PageNote(code: String(repeating: "x", count: 500_000), remarks: [])] {
            XCTAssertLessThan(note.text.utf8.count, PageNote.most + 1_000)
            XCTAssertTrue(note.text.hasSuffix("The end is cut off."))
        }
    }

    /// The dialog and the page behind it had 60,000 each.
    func testWhatIsBehindADialogSharesTheRoomWithIt() async {
        var covered = page(element("AXGroup", "AXApplicationDialog", paragraph(String(repeating: "We use cookies. ", count: 3_000))))
        covered.plain = String(repeating: "You have 30 days. ", count: 10_000)
        let safari = FakeBrowser(covered)
        safari.bundleID = "com.apple.Safari"
        let note = await read(safari)
        XCTAssertLessThan(note.text.utf8.count, PageNote.most)
        XCTAssertTrue(note.text.contains("30 days") && note.text.contains("(cut here)"))
    }

    // MARK: - Nested deeply

    /// Reading goes down by functions that call themselves, on a thread of the pool, which has little room.
    func testAPageThatIsNestedVeryDeeplyIsReadOnAnyThread() async {
        let ways: [(FakeElement) -> FakeElement] = [
            { element("AXGroup", $0) }, { table([[$0]]) }, { element("AXList", "AXContentList", element("AXGroup", $0)) },
            { inner in
                var link = element("AXLink", to: "https://shop.example/a")
                link.children = [inner, words("x")]
                return link
            },
        ]
        for (number, wrap) in ways.enumerated() {
            let tree = page((0..<400).reduce(paragraph("Deep")) { inner, _ in wrap(inner) }, paragraph("Below"))
            let reader = reader(FakeBrowser(tree))
            let note = await Task.detached { await reader.read(.text, of: .front, at: nil, mayAsk: true) }.value
            XCTAssertTrue(note.text.contains("its end is missing") || note.text.contains("no text"), "\(number): \(note.text.suffix(300))")
        }
    }
}
