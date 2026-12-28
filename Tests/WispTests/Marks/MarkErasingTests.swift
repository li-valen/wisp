import WispCore
import XCTest
@testable import Wisp

/// What goes, and what stays: the newest thing first, single marks by their name, and what a scroll, another page or a step of Wisp's own takes.
@MainActor
final class MarkErasingTests: MarkTestCase {
    /// Two answers that are kept, and a third one.
    private func three() {
        for (x, name) in [(400, "A"), (700, "B")] {
            answer("@circle \(x) 300 80 40 \"\(name)\"\n", on: [chrome])
            XCTAssertTrue(drawings.keepMarks())
        }
        answer("@circle 900 600 80 40 \"C\"\n", on: [chrome])
        drawings.looked(at: [chrome])
    }

    func testTheNewestGoesFirst() {
        three()
        drawings.wipeNewest()
        XCTAssertEqual([counts, [keptLabels.count]], [[0, 0], [2]])
        XCTAssertTrue(note().contains("wiped") && note().contains("\"C\""), note())
        drawings.wipeNewest()
        XCTAssertEqual(keptLabels, [["A"]])
        drawings.wipeNewest()
        XCTAssertEqual(keptLabels, [])
        three()
        drawings.wipeMarks()
        XCTAssertEqual([counts, [keptLabels.count]], [[0, 0], [0]], "\"Clear the marks\" means all of them")
    }

    func testWhatCannotBeSeenIsNotTakenAway() {
        let other = DeskWindow(number: 9, process: 300, frame: CGRect(x: 0, y: 0, width: 700, height: 982))
        answer("@circle 1000 300 80 40 \"Right\"\n", on: [chrome])
        XCTAssertTrue(drawings.keepMarks())
        answer("@circle 100 300 80 40 \"Left\"\n", on: [chrome])
        XCTAssertTrue(drawings.keepMarks())
        drawings.looked(at: [other, chrome])
        XCTAssertEqual(seen, ["Right"])
        drawings.wipeNewest()
        XCTAssertEqual(keptLabels, [["Left"]], "Kept later, but nobody sees it")
        drawings.wipeNewest()
        XCTAssertEqual(keptLabels, [["Left"]])
    }

    /// What one answer marked on two screens was kept together and goes together.
    func testBothScreensOfAnAnswerGoTogether() {
        answer(Self.ring + "@circle 10 20 30 40 \"There\" s2\n")
        XCTAssertTrue(drawings.keepMarks())
        XCTAssertEqual(keptLabels.count, 2)
        drawings.wipeNewest()
        XCTAssertEqual(keptLabels, [])
    }

    // MARK: One mark

    func testOneMarkCanBeTakenAwayByItsName() {
        answer("@circle 400 300 80 40 \"Share\"\n@step 1 700 300 \"Open\"\n@step 2 700 500 \"Save as\"\n@arrow 900 300 1000 400 \"Here\"\n")
        let before = drawings.screens[0]
        XCTAssertTrue(drawings.eraseMark(namedIn: "Clear the Share ring"))
        XCTAssertEqual(seen, ["Open", "Save as", "Here"])
        XCTAssertTrue(drawings.eraseMark(namedIn: "Remove number two, please"))
        XCTAssertEqual(seen, ["Open", "Here"])
        XCTAssertEqual(drawings.screens[0].layer, before.layer, "The others are not drawn anew")
        XCTAssertEqual(drawings.screens[0].markedAreas, [before.markedAreas[1], before.markedAreas[3]])
        XCTAssertFalse(note().contains("Share") || note().contains("Save as"), note())
        for other in ["Clear the Export ring", "Remove number three", "Remove the Open button", "Delete the file with the ring"] {
            XCTAssertFalse(drawings.eraseMark(namedIn: other), other)
        }
        XCTAssertTrue(drawings.eraseMark(namedIn: "Take the arrow away"))
        XCTAssertTrue(drawings.eraseMark(namedIn: "Clear number one"))
        XCTAssertEqual(counts, [0, 0])
        XCTAssertFalse(drawings.hasAnyMarks)
    }

    func testAKeptOneGoesByItsNameAndTheNewestOfTwo() {
        three()
        XCTAssertTrue(drawings.eraseMark(namedIn: "Clear the ring around A"))
        XCTAssertEqual(keptLabels, [["B"]])
        XCTAssertEqual(counts, [1, 0])
        XCTAssertTrue(drawings.eraseMark(namedIn: "Clear that ring"))
        XCTAssertEqual([counts, [keptLabels.count]], [[0, 0], [1]])
    }

    // MARK: Scrolling

    /// The ring is on a button of the toolbar, and the underline on text.
    func testScrollingLeavesWhatDoesNotScroll() {
        let button = CGRect(x: 100, y: 900, width: 84, height: 28), link = CGRect(x: 300, y: 600, width: 84, height: 20)
        keeper.fit = { MarkFit(controls: [button, link], fixed: [button], window: TwoDisplays.laptop.frame) }
        func pixels(_ rect: CGRect) -> String {
            let scale = 1600 / 1512.0
            return [rect.minX, 982 - rect.maxY, rect.width, rect.height].map { "\(Int(($0 * scale).rounded()))" }.joined(separator: " ")
        }
        answer("@circle \(pixels(button)) \"Share\"\n@circle \(pixels(link)) \"Link\"\n@underline 400 700 80 \"Text\"\n@arrow 300 300 150 72 \"Tip\"\n", on: [chrome])
        XCTAssertTrue(drawings.keepMarks())
        XCTAssertFalse(keeper.staysWhenScrolled)
        drawings.looked(at: [chrome])
        drawings.scrolled(at: CGPoint(x: 700, y: 500))
        XCTAssertEqual(keptLabels, [["Share", "Tip"]])
        XCTAssertTrue(keeper.staysWhenScrolled)
        drawings.scrolled(at: CGPoint(x: 700, y: 500))
        XCTAssertEqual(keptLabels, [["Share", "Tip"]])
        drawings.looked(at: [chrome.moved(by: 50)])
        XCTAssertEqual(keptLabels, [])
    }

    // MARK: Another page in the same window

    func testAnotherPageHidesThemUntilTheFirstOneIsBack() {
        answer(Self.ring, on: [chrome])
        XCTAssertTrue(drawings.keepMarks())
        drawings.looked(at: [chrome])
        for title in ["(3) Pricing", "Pricing", nil, ""] {
            drawings.looked(at: [chrome.called(title)])
            XCTAssertEqual(seen, ["Share"], "\(title ?? "no title")")
        }
        drawings.looked(at: [chrome.called("Calendar")])
        XCTAssertEqual(seen, [])
        XCTAssertFalse(keeper.isShowing, "Escape belongs to the calendar")
        drawings.looked(at: [chrome])
        XCTAssertEqual(seen, ["Share"])
    }

    /// While Wisp explains, pages change because the person does what it says.
    func testMarksThatNobodyKeptDoNotMindTheTitle() {
        answer(Self.ring, on: [chrome])
        drawings.looked(at: [chrome])
        drawings.looked(at: [chrome.called("Calendar")])
        XCTAssertEqual(seen, ["Share"])
    }

    func testWhatDoesNotScrollDoesNotMindTheTitleEither() {
        keeper.fit = { MarkFit(controls: [CGRect(x: 370, y: 655, width: 90, height: 44)], fixed: [CGRect(x: 370, y: 655, width: 90, height: 44)], window: nil) }
        answer(Self.ring, on: [chrome])
        XCTAssertTrue(drawings.keepMarks())
        drawings.looked(at: [chrome])
        drawings.looked(at: [chrome.called("Calendar")])
        XCTAssertEqual(seen, ["Share"], "It is in the toolbar")
    }

    // MARK: A step of Wisp's own

    func testAStepTakesTheMarksOfItsWindowOnly() {
        let notes = DeskWindow(number: 9, process: 300, frame: CGRect(x: 1512, y: -300, width: 2560, height: 1440))
        for (window, left) in [
            (.front, [["There"]]), (.numbered(9), [["Share"]]), (.none, [["Share"], ["There"]]),
        ] as [(Drawings.ChangedWindow, [[String]])] {
            drawings.wipeMarks()
            answer(Self.ring + "@circle 10 20 30 40 \"There\" s2\n", on: [chrome, notes])
            XCTAssertTrue(drawings.keepMarks())
            drawings.looked(at: [chrome, notes])
            drawings.screenChanges(window)
            XCTAssertEqual(keptLabels, left, "\(window)")
        }
    }

    // MARK: How long

    func testAWindowOfTheSameAppCoversThemToo() {
        answer(Self.ring, on: [chrome, slack])
        XCTAssertTrue(drawings.keepMarks())
        drawings.looked(at: [chrome, slack])
        let second = DeskWindow(number: 17, process: 100, frame: chrome.frame)
        drawings.looked(at: [second, chrome, slack])
        XCTAssertEqual(seen, [])
        drawings.scrolled(at: CGPoint(x: 700, y: 500))
        XCTAssertEqual(keptLabels, [["Share"]], "That was in the other window")
        drawings.looked(at: [chrome, second, slack])
        XCTAssertEqual(seen, ["Share"])
        drawings.looked(at: [DeskWindow(number: 18, process: 100, frame: CGRect(x: 300, y: 600, width: 300, height: 200)), chrome])
        XCTAssertEqual(seen, ["Share"], "A list of suggestions soon goes again")
    }

    func testAMorningInAnotherAppTakesNothingAway() {
        answer(Self.ring, on: [chrome, slack])
        XCTAssertTrue(drawings.keepMarks())
        drawings.looked(at: [slack, chrome])
        time += .seconds(3600)
        drawings.looked(at: [slack, chrome])
        drawings.looked(at: [chrome, slack])
        XCTAssertEqual(seen, ["Share"])
    }

    func testSayingItTwiceCountsOnlyAtOnce() {
        answer(Self.ring, on: [chrome])
        XCTAssertTrue(drawings.keepMarks())
        time += .seconds(5)
        XCTAssertTrue(drawings.keepMarks())
        time += .seconds(60)
        XCTAssertFalse(drawings.keepMarks(), "By then \"keep it\" answers something else")
        XCTAssertTrue(keeper.isShowing)
    }
}
