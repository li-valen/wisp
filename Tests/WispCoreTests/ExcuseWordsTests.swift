import XCTest
@testable import WispCore

/// The first sentences are real ones: 0.8.0 had answered 37 of 100 such questions like this.
final class ExcuseWordsTests: XCTestCase {
    private func isExcuse(_ answer: String, to question: String = "How long does it take to Springfield") -> Bool? {
        ExcuseWords(question: question).isExcuse(answer, isWhole: true)
    }

    func testWhatIsMissingIsNoAnswer() {
        for answer in [
            "I can't tell from here, since nothing on your screen shows the weather.", "I can't see it here, so open this Apple menu.",
            "I don't see any bus times on your screen. Which stop are you leaving from?", "I see nothing from Sofia in this inbox.",
            "I don't have your starting point.", "I don't have access to your location.", "I don't have live data, so I can't say.", "I'm not able to look that up.",
            "I can’t check today's traffic.", "I have no way to know that.", "I'd need to know where you are.", "I only see your code here.",
            "Your Wi-Fi name isn't showing, so open System Settings here.", "There's no coffee on this shopping list. Did you mean that?",
            "This page doesn't show Streamly's basic price, only Premium charges.", "Nothing about one is on your screen.",
        ] { XCTAssertEqual(isExcuse(answer), true, answer) }
    }

    func testAskingBackWhatALookWouldAnswerIsNoneEither() {
        for answer in [
            "Which Springfield do you mean, and where are you starting from?", "Where are you starting from? I don't see it in this chat.",
            "Which airport, and where would you be starting from?", "Which town or city are you in? Sunset depends on where you are.", "Where are you?",
            "Do you mean road traffic, and if so, to where?", "How long does your trip home usually take?", "Would you like me to look in Mail?",
            "Which city is the ride in, and roughly how far are you going?", "Should I search for it?", "Which line do you mean: the first or the last?",
            "Which team?", "Which restaurant, what day and time, and for how many people?", "Happy to. Which restaurant or area, and when?",
        ] { XCTAssertEqual(isExcuse(answer), true, answer) }
    }

    func testNeitherIsSendingThemToLookOrTellingWhatWasTrueOnce() {
        for answer in [
            "You could check the Weather app.", "You can look that up in Maps.", "Tell me your starting point and I'll work it out.", "Let me know where you're leaving from.",
            "That depends on where you start.", "As far as I know, it's Sanae Takaichi, though that could have changed.", "The latest I know for sure is 799 dollars.",
            "The newest major version I know of is Node 26.", "From memory, it's about 90 minutes.",
        ] { XCTAssertEqual(isExcuse(answer), true, answer) }
    }

    func testAnAnswerIsNone() {
        for answer in [
            "It's about why the sea rises twice a day.", "Jane Austen did, in 1815.", "The walk takes 18 minutes.", "Yes, today your board meeting runs from two to four.",
            "Your registration has spaces, so type it as NH48KTR.", "Click the Reply arrow at the top to answer Priya.", "Take the Azores Wings nonstop.",
            "They want you to confirm by Monday noon.", "Let me look at the route.", "What you see here, is the kernel.", "How you get there is up to you.", "It says yes to Friday.",
            "You can't divide by zero.", "I'd take the nonstop.", "I don't think so.", "Where the lines cross, both are equal.", "This page shows no errors at all, so it's fine.",
            "Which makes it even.", "Why the delay? A storm closed the airport.", "What changed? Two lines in the second function.", "I can't read out passwords.", "I don't see your password here, and I wouldn't say it.",
        ] { XCTAssertEqual(isExcuse(answer), false, answer) }
    }

    /// "Tell Sofia I'm late" to the wrong Sofia is worse than a question.
    func testWhoeverWantsSomethingDoneCanBeAskedAboutIt() {
        XCTAssertEqual(isExcuse("Which Sofia do you mean?", to: "Tell Sofia I'm running late"), false)
        XCTAssertEqual(isExcuse("What should it say?", to: "Write an email to Anna"), false)
        XCTAssertEqual(isExcuse("Which train, and when?", to: "Cancel my train"), false)
        XCTAssertEqual(isExcuse("Which country has the most islands?", to: "Quiz me on geography"), false)
        XCTAssertEqual(isExcuse("Which restaurant, what day, and for how many people?", to: "Book a table for dinner"), true, "Looking for one does no harm")
        XCTAssertEqual(isExcuse("I can't see your messages here.", to: "Tell Sofia I'm running late"), true)
        XCTAssertEqual(isExcuse("You can look for it in the menu.", to: "How do I find a word"), false)
    }

    /// A first word tells nothing, and a line that draws is not said.
    func testItIsDecidedWithTheFirstSentenceAndNotBefore() {
        let words = ExcuseWords(question: "Is it nice outside")
        XCTAssertNil(words.isExcuse("I can", isWhole: false))
        XCTAssertNil(words.isExcuse("@circle 12 40 100 20 \"here\"\n", isWhole: false))
        XCTAssertNil(words.isExcuse("Sure. ", isWhole: false))
        XCTAssertNil(words.isExcuse("Which city is the ride in, and", isWhole: false), "The end says whether it is a question")
        XCTAssertNil(words.isExcuse("What changed? ", isWhole: false), "Claude may answer it itself")
        XCTAssertEqual(words.isExcuse("What changed? The", isWhole: false), false)
        XCTAssertEqual(words.isExcuse("@circle 12 40 100 20 \"here\"\nI can't tell from here, since", isWhole: false), true)
        XCTAssertEqual(words.isExcuse("It's 20 degrees out there, so", isWhole: false), false)
        XCTAssertEqual(words.isExcuse("Happy to. Which town are you in?", isWhole: true), true)
        XCTAssertEqual(words.isExcuse("@board flow \"Tea\"\n", isWhole: true), false, "Nothing was said")
        XCTAssertEqual(words.isExcuse("", isWhole: true), false)
        XCTAssertEqual(words.isExcuse("@circle 12 40 100 20 \"here\"\nClick the", isWhole: false), false, "The first word is enough")
        XCTAssertNil(words.isExcuse("@circle 12 40 100 20 \"here\"\nClick", isWhole: false), "It may be another one yet")
        XCTAssertEqual(words.isExcuse("@board text \"List\"\n@text \"One", isWhole: false), false, "A board is an answer, and may take a while")
    }
}
