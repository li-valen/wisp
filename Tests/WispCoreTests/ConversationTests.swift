import XCTest
@testable import WispCore

final class ConversationTests: XCTestCase {
    func testKeepsTheLatestExchangesInOrder() {
        let all = (1...13).map { Exchange(user: "Question \($0)", assistant: "Answer \($0)") }
        let conversation = all.reduce(Conversation()) { $0.adding($1) }
        XCTAssertEqual(conversation.exchanges, Array(all.suffix(Conversation.limit)))
    }

    func testAddingLeavesTheOriginalUnchanged() {
        let empty = Conversation()
        _ = empty.adding(Exchange(user: "a", assistant: "b"))
        XCTAssertEqual(empty.exchanges, [])
    }

    // MARK: - Replies that are cut off

    private func draft(_ deltas: [String]) -> (draft: ReplyDraft, spoken: [String]) {
        deltas.reduce((ReplyDraft(question: "How does this work?"), [])) { result, delta in
            let (next, sentences) = result.0.appending(delta)
            return (next, result.1 + sentences)
        }
    }

    func testInterruptedReplyKeepsWhatWasSpoken() {
        let (draft, spoken) = draft(["First, open the ", "menu. Then choose Export. After th"])
        XCTAssertEqual(spoken, ["First, open the menu.", "Then choose Export."])
        XCTAssertEqual(
            draft.interrupted,
            Exchange(user: "How does this work?", assistant: "First, open the menu. Then choose Export.")
        )
    }

    func testReplyInterruptedBeforeAnySpeechLeavesNothing() {
        XCTAssertNil(ReplyDraft(question: "Why?").interrupted)
        XCTAssertNil(draft(["Because the"]).draft.interrupted)
    }

    func testInterruptedReplyNeverContainsATag() {
        let (draft, _) = draft(["It is up there. ", "[POINT:12,3"])
        XCTAssertEqual(draft.interrupted?.assistant, "It is up there.")
    }

    func testFinishedReplyHasTheWholeTextAndTheRestToSpeak() {
        let (draft, spoken) = draft(["It is up", " there. Press it [POINT:1,2:Save]"])
        XCTAssertEqual(draft.text, "It is up there. Press it [POINT:1,2:Save]")
        XCTAssertEqual(spoken + draft.finish(), ["It is up there.", "Press it"])
    }

    // MARK: - Several replies in one answer

    func testTheNextReplyStartsAfreshAndNothingThatWasSpokenIsForgotten() {
        let (first, spoken) = draft(["Sure, opening it. One mom", "ent"])
        let (next, rest) = first.ending()
        XCTAssertEqual(spoken + rest, ["Sure, opening it.", "One moment"])
        XCTAssertEqual(next.text, "")
        let (second, more) = next.appending("It is open now. And")
        XCTAssertEqual(more, ["It is open now."])
        XCTAssertEqual(second.interrupted?.assistant, "Sure, opening it. One moment It is open now.")
    }
}
