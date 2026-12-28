import Foundation
import WispCore
import XCTest

/// The list of questions: what is kept of each, which of them belong to the conversation, and the file.
final class DiaryBookTests: XCTestCase {
    private let start = Date(timeIntervalSince1970: 1_798_300_000)

    private func entry(
        _ question: String, _ answer: String? = "Yes.", after seconds: TimeInterval = 0, steps: [DiaryEntry.Step] = [], ending: DiaryEntry.Ending = .answered
    ) -> DiaryEntry {
        DiaryEntry(date: start.addingTimeInterval(seconds), question: question, answer: answer, steps: steps, ending: ending)
    }

    private func book(_ count: Int, answered: (Int) -> Bool = { _ in true }) -> DiaryBook {
        (0 ..< count).reduce(DiaryBook()) { $0.adding(entry("Q\($1)", answered($1) ? "A\($1)" : nil, after: Double($1)), note: nil) }
    }

    // MARK: - Keeping

    func testTheOldestQuestionGoesWhenThereAreTooMany() {
        let full = book(DiaryBook.mostQuestions + 3)
        XCTAssertEqual(full.entries.count, 200)
        XCTAssertEqual(full.entries.first?.question, "Q3")
        XCTAssertEqual(full.entries.last?.question, "Q202")
    }

    func testMoreOfAnAnswerIsAddedToIt() {
        let before = book(2)
        let after = before.continuing("Q1", with: "And more.")
        XCTAssertEqual(after.entries.map(\.answer), ["A0", "A1 And more."])
        XCTAssertEqual(after.entries.map(\.id), before.entries.map(\.id))
        XCTAssertEqual(before.continuing("Q0", with: "And more."), before, "only the last answer can go on")
        XCTAssertEqual(DiaryBook().continuing("Q0", with: "And more."), DiaryBook())
        let silent = DiaryBook().adding(entry("Why?", nil), note: nil).continuing("Why?", with: "Because.")
        XCTAssertEqual(silent.entries.map(\.answer), ["Because."])
    }

    func testAnAnswerThatWasTakenBackIsNotKept() {
        let after = book(2).withdrawing("Q1")
        XCTAssertEqual(after.entries.map(\.answer), ["A0", nil])
        XCTAssertEqual(after.withdrawing("Q0"), after, "only the last one")
    }

    func testOneQuestionCanBeDeletedAndPutBack() {
        let before = book(3)
        let after = before.removing(before.entries[1].id)
        XCTAssertEqual(after.entries.map(\.question), ["Q0", "Q2"])
        XCTAssertEqual(after.restoring(before.entries[1]), before)
        XCTAssertEqual(before.restoring(before.entries[1]), before, "it is there once")
    }

    // MARK: - The conversation

    func testTheConversationIsTheTenAnswersThatClaudeKnows() {
        XCTAssertEqual(book(4).talk.map(\.question), ["Q0", "Q1", "Q2", "Q3"])
        XCTAssertEqual(book(15).talk.map(\.question), (5 ..< 15).map { "Q\($0)" })
        // Without an answer a question takes no place, but it belongs to what goes on around it.
        let gaps = book(15) { $0 % 2 == 0 }
        XCTAssertEqual(gaps.talk.map(\.question), (0 ..< 15).map { "Q\($0)" })
        XCTAssertEqual(gaps.talk.compactMap(\.exchange).count, 8)
        XCTAssertEqual(book(30) { $0 % 2 == 0 }.talk.first?.question, "Q10")
        XCTAssertEqual(DiaryBook().talk, [])
    }

    func testForgettingTakesTheConversationAndLeavesWhatIsOlder() {
        let after = book(15).adding(entry("Send it", "Okay.", after: 20), note: "It was not finished.").forgettingTalk(at: start.addingTimeInterval(30))
        XCTAssertEqual(after.entries.map(\.question), (0 ..< 6).map { "Q\($0)" })
        XCTAssertNil(after.note)
        XCTAssertEqual(after.talk, [], "what is left belongs to no conversation")
        let next = after.adding(entry("New", after: 40), note: nil)
        XCTAssertEqual(next.talk.map(\.question), ["New"])
        XCTAssertEqual(next.forgettingTalk(at: start.addingTimeInterval(50)).entries, after.entries)
    }

    func testAConversationGoesOnForADay() {
        let talk = book(3)
        let last = talk.entries[2].date
        XCTAssertEqual(talk.resumed(at: last.addingTimeInterval(23 * 3600)), talk)
        let late = talk.adding(entry("Send it", after: 3), note: "Not finished.").resumed(at: last.addingTimeInterval(25 * 3600))
        XCTAssertEqual(late.entries.count, 4, "the list keeps them")
        XCTAssertEqual(late.talk, [])
        XCTAssertNil(late.note)
        // Wisp is started once more an hour after the next question. The old conversation does not come back with it.
        let next = late.adding(entry("New", after: 26 * 3600), note: nil).resumed(at: start.addingTimeInterval(27 * 3600))
        XCTAssertEqual(next.talk.map(\.question), ["New"])
        XCTAssertEqual(DiaryBook().resumed(at: start).entries, [])
    }

    func testANoteIsOnlyThatOfTheLastQuestion() {
        let stopped = book(1).adding(entry("Send it", after: 5), note: "Not finished.")
        XCTAssertEqual(stopped.note?.text, "Not finished.")
        XCTAssertNil(stopped.adding(entry("Go on", after: 6), note: nil).note)
    }

    /// It names what stood on the screen, so it must not outlive the question that it belongs to.
    func testANoteGoesWithItsQuestion() throws {
        let stopped = book(1).adding(entry("Send it", after: 5), note: "Not finished.")
        let (first, task) = (stopped.entries[0], stopped.entries[1])
        XCTAssertEqual(stopped.removing(first.id).note?.text, "Not finished.")
        let without = stopped.removing(task.id)
        XCTAssertNil(without.note)
        XCTAssertFalse(String(decoding: try without.json(), as: UTF8.self).contains("Not finished"))
        XCTAssertEqual(without.restoring(task, note: stopped.note), stopped)
        XCTAssertNil(without.restoring(task).note)
        // The next question came to nothing, and Claude has still to be told. That one can go by itself.
        let again = stopped.adding(entry("Go on", nil, after: 6, ending: .interrupted), note: nil, keepsNote: true)
        XCTAssertEqual(again.note?.question, task.id)
        XCTAssertEqual(again.removing(again.entries[2].id).note, stopped.note)
        XCTAssertNil(again.removing(task.id).note)
        // Something newer has to be told by now.
        let newer = without.adding(entry("Mail it", after: 7), note: "Broke off.")
        XCTAssertEqual(newer.restoring(task, note: stopped.note).note?.text, "Broke off.")
        XCTAssertNil(stopped.withoutNote().note)
        XCTAssertEqual(stopped.withoutNote().entries, stopped.entries)
    }

    // MARK: - Boards

    /// As the shelf counts them: a board belongs to the answer that drew on it last, and only those of the last ten answers count.
    func testTheBoardsOfTheConversationKnowTheirAnswer() throws {
        let (tree, flow) = (UUID(), UUID())
        let one = book(1).drawing(tree)
        XCTAssertEqual(one.boards, [tree: 0])
        XCTAssertEqual(one.drawing(tree), one)
        let two = one.adding(entry("And?", nil, after: 1, ending: .stopped), note: nil).adding(entry("Go on", after: 2), note: nil).drawing(flow)
        XCTAssertEqual(two.boards, [tree: 0, flow: 1], "a question without an answer does not count")
        XCTAssertEqual(two.drawing(tree).boards, [tree: 1, flow: 1])
        XCTAssertEqual(two.releasing(tree).boards, [flow: 1], "it was copied")
        XCTAssertEqual(try DiaryBook(json: two.json()).boards, two.boards)
        XCTAssertEqual((3 ..< 12).reduce(two) { $0.adding(entry("Q\($1)", after: Double($1)), note: nil) }.boards, [flow: 0], "the first answer is forgotten by now")
        let over = two.startingAnew(at: start.addingTimeInterval(20))
        XCTAssertEqual(over.boards, [:])
        XCTAssertEqual(over.drawing(tree), over, "nothing was asked since")
        XCTAssertEqual(DiaryBook().drawing(tree), DiaryBook())
    }

    // MARK: - The file

    func testABookComesBackFromItsFile() throws {
        let steps = [DiaryEntry.Step(words: "open \"Notes\"", state: .done), DiaryEntry.Step(words: "type 13 characters", state: .cutOff)]
        let full = book(3).adding(entry("Write “a/b” ü 数", nil, after: 9.123456, steps: steps, ending: .stopped), note: "Not finished.")
            .startingAnew(at: Date(timeIntervalSinceNow: -7))
        let read = try DiaryBook(json: full.json())
        XCTAssertEqual(read, full)
        XCTAssertEqual(read.entries.last?.steps, steps)
    }

    func testAFileOfALaterWispIsNotRead() throws {
        let text = String(decoding: try book(1).json(), as: UTF8.self)
        XCTAssertTrue(text.contains("\"version\" : 1"), text)
        for bad in [text.replacingOccurrences(of: "\"version\" : 1", with: "\"version\" : 2"), String(text.dropLast(20)), "", "[]"] {
            XCTAssertThrowsError(try DiaryBook(json: Data(bad.utf8)), bad)
        }
    }

    func testTwoFilesBecomeOneList() {
        let (first, second) = (book(3), DiaryBook().adding(entry("Between", after: 1.5), note: "Told."))
        let both = first.merged(with: second)
        XCTAssertEqual(both.entries.map(\.question), ["Q0", "Q1", "Between", "Q2"])
        XCTAssertEqual(both.merged(with: first), both)
    }
}
