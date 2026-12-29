import XCTest
@testable import EarsBench

final class ScoringTests: XCTestCase {
    func testCaseAndPunctuationAreNoErrors() {
        XCTAssertEqual(Score("open the settings", against: "Open the settings.").errors, 0)
    }

    func testCountsWordsThatAreOtherMissingAndTooMany() {
        XCTAssertEqual(Score("scroll town", against: "Scroll down.").errors, 1)
        XCTAssertEqual(Score("scroll", against: "Scroll down.").errors, 1)
        XCTAssertEqual(Score("scroll down now", against: "Scroll down.").errors, 1)
        XCTAssertEqual(Score("", against: "Scroll down.").errors, 2)
    }

    func testDigitsAreAsRightAsWords() {
        XCTAssertEqual(Score("Set a timer for 25 minutes", against: "Set a timer for twenty five minutes.").errors, 0)
        XCTAssertEqual(Score("Move the meeting to 10:30.", against: "Move the meeting to {ten thirty}.").missedNames, [])
        XCTAssertEqual(Score("What is 17% of 340?", against: "What is seventeen percent of three hundred and forty?").errors, 0)
    }

    func testFillerIsNoError() {
        XCTAssertEqual(Score("Can you open the settings?", against: "Um, can you, uh, open the settings?").errors, 0)
    }

    func testNamesHaveToBeSpelledRight() {
        XCTAssertEqual(Score("Go to over leaf", against: "Go to {Overleaf}").missedNames, ["Overleaf"])
        XCTAssertEqual(Score("Open visual studio code", against: "Open {Visual Studio Code}.").missedNames, [])
        XCTAssertEqual(Score("Switch to X code", against: "Switch to {Xcode}.").missedNames, ["Xcode"])
    }

    func testSeveralSpellingsCount() {
        XCTAssertEqual(Reference.spellings(of: "It is [gray|grey] [now|today]").count, 4)
        XCTAssertEqual(Score("it is grey", against: "It is [gray|grey].").errors, 0)
    }

    func testEverySentenceIsRead() {
        XCTAssertGreaterThanOrEqual(Sentences.all.count, 60)
        XCTAssertEqual(Set(Sentences.all.map(\.id)).count, Sentences.all.count)
        XCTAssertEqual(Set(Sentences.all.map(\.kind)), Set(Sentence.Kind.allCases))
        XCTAssertTrue(Sentences.all.allSatisfy { !$0.spoken.contains("{") && !$0.spoken.contains("//") })
    }

    func testWhatIsSpokenCanBeSpelledAnotherWay() {
        XCTAssertEqual(Sentences.all.first { $0.written.contains("Xcode") }?.spoken, "Switch to X code.")
    }
}

extension ScoringTests {
    func testExpectedWordsThatNobodySaidAreCounted() {
        let expected = ["Wisp", "coset"]
        XCTAssertEqual(Score("Why does every coset cost that much", against: "Why does every cost cost that much", expecting: expected).invented, ["coset"])
        XCTAssertEqual(Score("Hey Wisp", against: "Hey {Wisp}.", expecting: expected).invented, [])
    }
}
