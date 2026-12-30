import HeadStartCore
import WispCore
import XCTest
@testable import WispHandsCore

/// Commands in the middle of a sentence, as its words come in.
final class LiveCommandsTests: XCTestCase {
    private static let names = OpenNames(apps: { ["Notes", "Calendar", "Safari", "Mail"].map { AppName(name: $0, isRunning: true) } }, folders: { [] })

    private func wish(_ words: String) -> InstantWish? { InstantWords.wish(in: words, isSpoken: true, among: Self.names) }

    /// Hands over one text after the other, and after the last one it is at rest. Returns what was done with each.
    private func done(_ texts: String..., restsAtTheEnd: Bool = true) -> (commands: [String], left: String) {
        var live = LiveCommands(), all: [String] = []
        for (index, text) in texts.enumerated() {
            while let found = live.next(in: text, isAtRest: restsAtTheEnd && index == texts.count - 1, wish: wish) {
                all.append(found.words)
                live = found.after
            }
        }
        return (all, live.rest(of: texts.last ?? ""))
    }

    func testEachIsDoneOnceAsItIsSaid() {
        let steps = done("open", "open Notes", "open Notes and", "open Notes and scroll", "open Notes and scroll down", "open Notes and scroll down and make", "open Notes and scroll down and make it louder")
        XCTAssertEqual(steps.commands, ["open Notes", "scroll down", "make it louder"])
        XCTAssertEqual(steps.left, "")
    }

    func testNothingIsDoneBeforeItIsCertainThatNoMoreWordsBelongToIt() {
        XCTAssertEqual(done("open Notes", restsAtTheEnd: false).commands, [])
        XCTAssertEqual(done("open Notes and", restsAtTheEnd: false).commands, [])
        XCTAssertEqual(done("open Notes on my phone").commands, [])
        XCTAssertEqual(done("scroll down and", restsAtTheEnd: false).commands, [])
    }

    func testARecognizerThatChangesItsMindDoesNothingTwice() {
        XCTAssertEqual(done("Open Notes and scroll", "Open the Notes and scroll down.", "Open notes, and scroll down").commands, ["Open Notes", "scroll down"])
        XCTAssertEqual(done("open Notes and scroll", "Hey open Notes and scroll down").commands.count, 2)
    }

    func testTheRestIsForClaude() {
        let steps = done("open Notes and write", "open Notes and write a list of planets")
        XCTAssertEqual(steps.commands, ["open Notes"])
        XCTAssertEqual(steps.left, "write a list of planets")
    }

    /// What cannot be undone with a word waits for the end of the sentence, and so does all that comes behind it.
    func testNoClickNoKeyAndNoLettersAreDoneLive() {
        for text in ["click and scroll down", "close the tab and open Notes", "undo and scroll down", "type hello and open Notes", "press enter and scroll up"] { XCTAssertEqual(done(text).commands, [], text) }
    }

    func testAQuestionIsNoCommand() {
        for text in ["how do I open Notes", "where is the chart button and what is it for", "why does it scroll down"] { XCTAssertEqual(done(text).commands, [], text) }
    }
}
