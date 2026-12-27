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
        var error: AccessError?
        var code = "Page: Shop\nHTML:\n<html>"

        init(_ pages: FakeElement...) { self.pages = pages }

        var questions: [PageQuestion] { lock.withLock { asked } }

        func page(of owner: PageOwner) throws -> OpenPage<FakeElement>? {
            if let error { throw error }
            guard let page = pages.first else { return nil }
            if pages.count > 1 { pages.removeFirst() }
            return OpenPage(
                element: page, app: "Chrome", bundleID: bundleID, process: 7, address: page.node.address,
                view: CGRect(x: 100, y: 200, width: 800, height: 600), isLoaded: isLoaded
            )
        }

        func code(_ question: PageQuestion, of page: OpenPage<FakeElement>) throws -> String {
            lock.withLock { asked.append(question) }
            if let trouble { throw trouble }
            return code
        }
    }

    final class Told: @unchecked Sendable {
        private let lock = NSLock()
        private var counts: [String: Int] = [:]
        var told: SettingsTold {
            SettingsTold(count: { key in self.lock.withLock { self.counts[key] ?? 0 } }, note: { key, count in self.lock.withLock { self.counts[key] = count } })
        }
    }

    private let told = Told()
    private let help = page(heading("Refunds", level: 1), paragraph("You have 30 days."))

    private func reader(_ browser: FakeBrowser) -> PageReader<FakeBrowser> { PageReader(browser, told: told.told, growth: .milliseconds(1)) }
    private func read(_ browser: FakeBrowser, _ wish: PageWish = .text, at place: CGPoint? = nil) async -> PageNote {
        await reader(browser).read(wish, of: .front, at: place)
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
        XCTAssertTrue(note.text.contains("nowhere on the page"))
    }

    func testWithoutAPageItSaysSo() async {
        let note = await read(FakeBrowser())
        XCTAssertEqual(note, .noPage)
        XCTAssertFalse(note.hasPage)
    }

    func testWithoutThePermissionItSaysSo() async {
        let browser = FakeBrowser(help)
        browser.error = .notAllowed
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
        browser.pages = (1...20).map { pages[$0 % 4] }
        let endless = await read(browser)
        XCTAssertTrue(endless.text.contains("its end is missing"), "whoever only has a part of it has to know that")
    }

    // MARK: - The code

    func testAPlaceIsAPartOfWhatCanBeSeen() async {
        let browser = FakeBrowser(help)
        let note = await read(browser, .element(.element(ElementID(3))), at: CGPoint(x: 500, y: 350))
        XCTAssertEqual(browser.questions.first?.subject, .place(x: 0.5, y: 0.25))
        XCTAssertEqual(browser.questions.first?.host, "shop.example")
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
        let first = await read(browser, .code), second = await read(browser, .code)
        XCTAssertTrue(first.text.contains("Allow JavaScript from Apple Events") && first.text.contains("Tell them"), first.text)
        XCTAssertTrue(second.text.contains("They know"), second.text)
        for note in [first, second] { XCTAssertTrue(note.text.contains("You have 30 days."), "the answer goes by the text") }
    }

    /// Safari hides the switch until another one is on. Nobody is sent through both at once.
    func testSafariTakesTwoStepsOneAtATime() async {
        let browser = FakeBrowser(help)
        (browser.bundleID, browser.trouble) = ("com.apple.Safari", .settingOff)
        let notes = [await read(browser, .code), await read(browser, .code), await read(browser, .code)].map(\.text)
        XCTAssertTrue(notes[0].contains("Show features for web developers") && !notes[0].contains("Allow JavaScript"), notes[0])
        XCTAssertTrue(notes[1].contains("Allow JavaScript from Apple Events") && !notes[1].contains("Show features"), notes[1])
        XCTAssertTrue(notes[2].contains("They know"), notes[2])
    }

    func testOnceItWorkedItMayBeMentionedAgain() async {
        let browser = FakeBrowser(help)
        browser.trouble = .settingOff
        _ = await read(browser, .code)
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
        for trouble in [PageTrouble.unanswered, .refused, .tookTooLong, .otherPage, .noScripts, .failed(-1)] {
            let browser = FakeBrowser(help)
            browser.trouble = trouble
            let note = await read(browser, .named("Refunds"))
            XCTAssertTrue(note.text.contains("You have 30 days."), "\(trouble)")
            XCTAssertFalse(note.text.contains("Tell them"), "nothing to turn on: \(trouble)")
        }
    }
}
