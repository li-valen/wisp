import HeadStartCore
import XCTest

final class ClearlyNamedAppTests: XCTestCase {
    private let apps = [
        "Notes", "Mail", "Safari", "Google Chrome", "Final Cut Pro", "Music", "Preview", "Microsoft Word", "Calendar", "备忘录",
    ].map { AppName(name: $0, isRunning: true) }

    private func app(in text: String) -> String? { ClearlyNamedApp.find(in: text, among: apps)?.name }

    func testFindsAnAppTheUserAsksFor() {
        XCTAssertEqual(app(in: "open Notes"), "Notes")
        XCTAssertEqual(app(in: "Um, please open the Notes app and write a list"), "Notes")
        XCTAssertEqual(app(in: "can you open final cut pro"), "Final Cut Pro")
        XCTAssertEqual(app(in: "Switch to Safari, then scroll down"), "Safari")
        XCTAssertEqual(app(in: "open Chrome"), "Google Chrome")
        XCTAssertEqual(app(in: "open Word and start a letter"), "Microsoft Word")
        XCTAssertEqual(app(in: "打开备忘录"), "备忘录")
    }

    func testLeavesEverythingElseAlone() {
        for text in [
            "don't open Notes", "how do I open Notes", "open notes about biology", "open mail from Anna",
            "open the music folder", "open the calendar event", "open word documents", "delete Notes", "Notes", "open", "",
            "open notes no wait", "open something in Safari", "close Notes and open Mail",
        ] {
            XCTAssertNil(app(in: text), text)
        }
    }

    /// Taking it back would be too late: the app is in front by then.
    func testAnyWordThatCanTakeItBackIsEnough() {
        for text in [
            "open Notes and actually don't", "open Notes and no wait", "open Notes then stop", "please do not open Notes", "never open Notes",
            "open Notes and never mind", "open Notes and don’t save anything", "open Notes and cancel that", "can you not open Notes",
        ] {
            XCTAssertNil(app(in: text), text)
        }
    }

    func testAnAppThatIsOnlyMentionedIsNotOpened() {
        for text in ["what is Notes", "what is Notes and how do I open it", "is Notes open", "Notes is open", "tell me how to open Notes", "I want to know what opening Notes does", "when I open Notes and type it crashes"] {
            XCTAssertNil(app(in: text), text)
        }
    }

    /// The name of WhatsApp starts with a mark that nobody sees.
    func testCharactersThatNobodySeesDoNotCount() {
        XCTAssertNotNil(ClearlyNamedApp.find(in: "open WhatsApp", among: [AppName(name: "\u{200E}WhatsApp", isRunning: true)]))
    }

    // MARK: - Pages

    private func page(in text: String) -> String? {
        let pages = [("Overleaf", "https://overleaf.com"), ("GitHub", "https://github.com"), ("Google Drive", "https://drive.google.com"), ("Notes", "https://notes.example")]
        return ClearlyNamedApp.find(in: text, among: apps + pages.map { AppName(name: $0.0, address: $0.1) })?.address
    }

    func testAPageComesUpOnceItIsClearWhatForThatIs() {
        XCTAssertEqual(page(in: "open Overleaf and compile my thesis"), "https://overleaf.com")
        XCTAssertEqual(page(in: "please open GitHub and then create an issue"), "https://github.com")
        for text in [
            "open Overleaf", "open Overleaf and", "open Overleaf and then", "open the thesis in Overleaf and compile it", "how do I open Overleaf and compile", "open GitHub and don't sign in",
            "open Overleaf projects and pick one", "open drive and make a folder", "what is Overleaf and what does it cost",
        ] { XCTAssertNil(page(in: text), text) }
    }

    /// Claude opens the address that has it already, and the first page would only be one more tab.
    func testAPageIsNotOpenedToSearchForSomething() {
        for text in ["open GitHub and search for swift", "open GitHub and then find my project", "open GitHub and look for it", "open GitHub and show me the issues"] { XCTAssertNil(page(in: text), text) }
    }

    func testAnAppOfThatNameComesFirst() {
        XCTAssertNil(page(in: "open Notes and write a list"))
        XCTAssertEqual(ClearlyNamedApp.find(in: "open Notes and write a list", among: apps + [AppName(name: "Notes", address: "https://notes.example")])?.name, "Notes")
    }

    func testDoesNotGuessBetweenTwoApps() {
        let twins = [AppName(name: "Google Docs", isRunning: true), AppName(name: "Microsoft Docs", isRunning: false)]
        XCTAssertNil(ClearlyNamedApp.find(in: "open docs", among: twins))
        let exact = twins + [AppName(name: "Docs", isRunning: false)]
        XCTAssertEqual(ClearlyNamedApp.find(in: "open docs", among: exact)?.name, "Docs")
    }
}
