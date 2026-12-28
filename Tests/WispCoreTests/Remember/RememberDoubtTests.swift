import XCTest
@testable import WispCore

/// When in doubt, a sentence is a question: what is kept instead of answered goes along with every question from then on. The sentences are in
/// `RememberSentences`.
final class RememberDoubtTests: XCTestCase {
    private func wish(_ sentence: String) -> RememberWish? { RememberWords.wish(in: sentence, apps: RememberWordsTests.apps) }

    private func assertNotKept(_ sentences: [String], as reasons: Set<NotKept>, line: UInt = #line) {
        for sentence in sentences {
            XCTAssertNil(wish(sentence), sentence, line: line)
            let reason = RememberWords.notKept(sentence)
            XCTAssertTrue(reason.map(reasons.contains) ?? false, "\(sentence): \(reason.map { "\($0)" } ?? "Claude is told nothing")", line: line)
        }
    }

    private func assertKept(_ sentences: [(sentence: String, text: String)], line: UInt = #line) {
        for (sentence, text) in sentences {
            guard case let .keep(said, app)? = wish(sentence) else { XCTFail("\(sentence): not kept", line: line); continue }
            XCTAssertEqual(Remembered.written(said), text, sentence, line: line)
            XCTAssertNil(app, sentence, line: line)
        }
    }

    // MARK: - Not kept

    func testAQuestionBehindAWishIsAnswered() { assertNotKept(RememberSentences.withMoreToDo, as: [.saidOtherwise, .onlyForNow]) }
    func testNobodyPromisesToActWithoutAsking() { assertNotKept(RememberSentences.withoutAsking, as: [.setting]) }
    func testNobodyPromisesAnotherVoice() { assertNotKept(RememberSentences.aboutTheVoice, as: [.setting]) }
    func testWhatIsOnlyTrueTodayIsNotKept() { assertNotKept(RememberSentences.onlyForNow, as: [.onlyForNow]) }
    func testWhatBelongsToTheExerciseIsNotKept() { assertNotKept(RememberSentences.forTheExercise, as: [.onlyForNow, .reminder]) }

    func testWordsThatAreNoNames() {
        for sentence in RememberSentences.noNames {
            XCTAssertNil(wish(sentence), sentence)
            XCTAssertNil(RememberWords.notKept(sentence), "\(sentence): nobody asked to have anything kept")
        }
    }

    // MARK: - Kept

    func testAllThatFreefallKeepsIsKept() { assertKept(RememberSentences.kept) }
    func testWhatOnlyLooksLikeAQuestionIsKept() { assertKept(RememberSentences.keptAllTheSame) }

    /// The rest of what Freefall takes for a preference, and where Wisp says no on purpose.
    func testWhatOnlyFreefallKeeps() {
        for sentence in [
            "I prefer dark mode", "I use Arc", "My name is Sam", "I always use Arc", "Always show the bookmarks bar", "Remember to buy milk",
            "Remember the milk",
        ] {
            XCTAssertNil(wish(sentence), sentence)
        }
        for text in ["I prefer dark mode", "I use Arc", "My name is Sam", "I always use Arc", "I never use Safari", "I like short answers"] {
            XCTAssertEqual(wish("Remember that \(text)"), .keep(text, in: nil), text)
        }
    }

    // MARK: - The day behind it

    func testWhatNeedsItsDayGetsIt() throws {
        let day = try XCTUnwrap(DateComponents(calendar: Calendar(identifier: .gregorian), year: 2026, month: 12, day: 27, hour: 12).date)
        for text in [
            "The exam is on Friday", "My exam is next week", "I take Math 12 this semester", "I'm moving to Paris in two months",
            "I haven't covered determinants yet", "I'm in Paris for two weeks", "Anna is back next Monday",
        ] {
            XCTAssertEqual(wish("Remember that \(text)"), .keep(text, in: nil), text)
            XCTAssertEqual(try Remembered().keeping(text, in: nil, on: day).facts, ["\(text) (said on December 27, 2026)"])
        }
        for text in [
            "We meet on Fridays", "The exam is on January 14", "I work out every Friday", "Lena's birthday is on May 4", "I use Arc",
            "I go home as soon as the sun sets", "My standup is every day at nine",
        ] {
            XCTAssertEqual(try Remembered().keeping(text, in: nil, on: day).facts, [text])
        }
    }

    func testTheDayIsNotSaidBackAndMakesNoSecondFact() throws {
        let week = 7 * 86_400.0, day = Date(timeIntervalSince1970: 1_798_372_800)
        let kept = try Remembered().keeping("The exam is on Friday", in: nil, on: day).keeping("the exam is on Friday", in: nil, on: day + week)
        XCTAssertEqual(kept.facts, ["The exam is on Friday (said on \(TimeWords.written(day + week)))"])
        XCTAssertEqual(RememberReply.kept("the exam is on Friday", in: nil), "Okay, the exam is on Friday.")
        XCTAssertEqual(RememberReply.list(kept), "The exam is on Friday, you said on \(TimeWords.written(day + week)).")
        XCTAssertEqual(RememberReply.forgotten(kept.places), "Okay, I forgot that the exam is on Friday.")
        XCTAssertEqual(kept.found("the exam is on Friday", by: .words), .these(kept.places))
        XCTAssertEqual(kept.found("the exam", by: .subject), .these(kept.places))
        XCTAssertEqual(kept.today(day), "Today is \(TimeWords.written(day)).", "Without it Claude cannot tell which Friday")
        XCTAssertNil(try Remembered().keeping("I use Arc", in: nil).today(day))
    }

    // MARK: - While somebody still talks

    /// Everyday questions go out while the person still talks. None of them may wait for a "from now on" that never comes.
    func testEverydayQuestionsKeepTheirHeadStart() {
        for sentence in RememberSentences.notHeldUp {
            XCTAssertNil(wish(sentence), sentence)
            let words = sentence.split(separator: " ")
            for count in 4 ... words.count {
                let soFar = words.prefix(count).joined(separator: " ")
                XCTAssertFalse(RememberWords.mayBecomeWish(soFar), "“\(soFar)” waits")
            }
        }
    }

    /// Once somebody has gone on to a question, that can go out early like any other.
    func testAQuestionBehindAWishGoesOutEarly() {
        for sentence in ["Remember that I'm a beginner, how do I export a PDF from here", "From now on answer in French, what is the capital of Spain"] {
            XCTAssertFalse(RememberWords.mayBecomeWish(sentence), sentence)
        }
    }
}
