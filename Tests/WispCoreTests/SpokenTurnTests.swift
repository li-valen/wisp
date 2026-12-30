import XCTest
@testable import WispCore

/// When somebody has said all that they want to say, on a clock that is made up.
final class SpokenTurnTests: XCTestCase {
    private let start = ContinuousClock.now
    private func at(_ milliseconds: Int) -> ContinuousClock.Instant { start + .milliseconds(milliseconds) }

    /// Somebody says this until `voice`, and the last word is known at `words`. Returns after how many milliseconds without a voice it is over.
    private func pause(_ text: String, voice: Int = 2_000, words: Int = 2_300, isSettled: Bool = true, _ hint: SpokenTurn.Hint = .init(tellsSettled: true)) -> Int? {
        var turn = SpokenTurn().voice(quietFor: .milliseconds(10), at: at(0)).voice(quietFor: nil, at: at(100)).hearing(text, at: at(words))
        if isSettled { turn = turn.settling() }
        turn = turn.voice(quietFor: .milliseconds(500), at: at(voice + 500))
        return turn.endsAt(hint).map { Int((at(voice).duration(to: $0) / .milliseconds(1)).rounded()) }
    }

    func testAnOrdinaryQuestionNeedsLessThanASecond() {
        XCTAssertEqual(pause("Where is the chart button"), 850)
        XCTAssertEqual(pause("Where is the chart button", .init(isAsked: true, tellsSettled: true)), 650, "Claude is on it already")
        XCTAssertEqual(pause("Scroll down", .init(isWhole: true, tellsSettled: true)), 500)
        XCTAssertEqual(pause("So what then"), 1_200, "After so few words they are more likely to go on")
    }

    func testAPauseInTheMiddleOfASentenceCutsNothing() {
        for hint in [SpokenTurn.Hint(tellsSettled: true), .init(isAsked: true, tellsSettled: true), .init(isWhole: true, tellsSettled: true)] { XCTAssertEqual(pause("Open Notes and then", hint), 2_500) }
    }

    /// The recognizer is late: what it has so far may lack the last words.
    func testItWaitsForWordsThatAreStillOnTheirWay() {
        XCTAssertEqual(pause("Where is", words: 4_000), 2_000, "as soon as they are there")
        XCTAssertEqual(pause("Where is the button", words: 2_300, isSettled: false), 300 + 1_200 + 800)
        XCTAssertEqual(pause("Where is the button", words: 3_200, .init()), 1_700, "Nobody says when they have settled, so they have to rest")
    }

    func testAsLongAsTheyTalkItIsNotOver() {
        var turn = SpokenTurn().voice(quietFor: .milliseconds(300), at: at(0)).hearing("Where is", at: at(500)).settling().voice(quietFor: nil, at: at(600))
        XCTAssertFalse(turn.isOver(at: at(3_000), .init(tellsSettled: true)))
        XCTAssertTrue(turn.isVoiceHeard)
        turn = turn.hearing("Where is the chart", at: at(3_000)).settling()
        XCTAssertFalse(turn.isOver(at: at(6_000), .init(tellsSettled: true)))
        XCTAssertTrue(turn.isOver(at: at(6_400), .init(tellsSettled: true)), "No new word for so long is somebody else, or a noise")
    }

    /// With music on nothing tells the voice from the room, so only the words count.
    func testInARoomThatIsNeverQuiet() {
        let turn = SpokenTurn().voice(quietFor: nil, at: at(0)).hearing("Where is the chart button", at: at(1_000)).settling()
        XCTAssertFalse(turn.isVoiceHeard)
        XCTAssertEqual(turn.endsAt(.init(tellsSettled: true)), at(3_000))
    }

    func testWithoutAWordThereIsNoTurn() {
        let turn = SpokenTurn().voice(quietFor: .seconds(9), at: at(0)).settling()
        XCTAssertNil(turn.endsAt())
        XCTAssertNil(turn.begunAt)
        XCTAssertEqual(turn.hearing("a", at: at(10)).hearing("a b", at: at(20)).begunAt, at(10))
    }
}
