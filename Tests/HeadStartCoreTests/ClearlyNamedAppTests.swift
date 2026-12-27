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

    func testDoesNotGuessBetweenTwoApps() {
        let twins = [AppName(name: "Google Docs", isRunning: true), AppName(name: "Microsoft Docs", isRunning: false)]
        XCTAssertNil(ClearlyNamedApp.find(in: "open docs", among: twins))
        let exact = twins + [AppName(name: "Docs", isRunning: false)]
        XCTAssertEqual(ClearlyNamedApp.find(in: "open docs", among: exact)?.name, "Docs")
    }
}
