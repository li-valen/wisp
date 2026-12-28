import WispCore
import XCTest
@testable import Wisp

/// When the words of the voice stand beside the ember, and when they give way.
@MainActor
final class CaptionsTests: CaptionsTestCase {
    // MARK: With the voice

    func testEachSentenceStandsThereWhileItIsSaid() async throws {
        give("Open the File menu.", "Then choose Export.")
        XCTAssertNil(shown, "Nothing is heard yet")
        try voice(at: "Open the File menu.")
        XCTAssertEqual(shown, "Open the File menu.")
        XCTAssertEqual(paper.slip?.isCaption, true)
        XCTAssertFalse(paper.isReading, "Nobody waits for it")
        clock.advance(by: .seconds(60))
        XCTAssertEqual(shown, "Open the File menu.", "It goes by the voice and not by a clock")
        let first = paper.slip?.id
        try voice(at: "Open the File menu.", past: "Open the ")
        XCTAssertEqual(paper.slip?.id, first, "It is the same slip for every word of it")
        try voice(at: "Then choose Export.")
        XCTAssertEqual(shown, "Then choose Export.")
        XCTAssertEqual(seen, ["Open the File menu.", "Then choose Export."], "One takes the place of the other, without a gap")
    }

    func testTheLastOneStaysAMomentLonger() async throws {
        give("Up here.")
        try voice(at: "Up here.")
        captions.voiceEnded()
        XCTAssertEqual(shown, "Up here.")
        try await pass(1400)
        XCTAssertEqual(shown, "Up here.")
        try await pass(100)
        XCTAssertNil(shown)
    }

    func testASentenceThatArrivesLateTakesThePlaceOfTheLastOne() async throws {
        give("Up here.")
        try voice(at: "Up here.")
        captions.voiceEnded()
        give("Then that.")
        next = .unknown
        XCTAssertEqual(shown, "Up here.")
        try voice(at: "Then that.")
        XCTAssertEqual(seen, ["Up here.", "Then that."])
    }

    func testALongSentenceIsCutWhereTheVoiceTakesABreath() throws {
        let sentence = SlipTextTests.long + "."
        let breaths = BreathGroups.split(sentence)
        give(sentence)
        said = breaths
        var slips: [WrittenVoice.Slip] = []
        for (index, breath) in breaths.enumerated() {
            captions.hears(Array(breaths[index...]), after: "", breath: BreathGroups.longest)
            let slip = try XCTUnwrap(paper.slip)
            let words = slip.text.lines.joined(separator: " ").replacing(" …", with: "")
            XCTAssertTrue(words.hasWords(of: breath.hasSuffix(",") && !words.contains(breath) ? String(breath.dropLast()) : breath), "\(breath) is not on \(words)")
            if slips.last != slip { slips += [slip] }
        }
        XCTAssertGreaterThan(slips.count, 1)
        XCTAssertLessThanOrEqual(slips.count, breaths.count)
        for slip in slips { XCTAssertLessThanOrEqual(slip.text.lines.count, 4) }
        XCTAssertEqual(slips.flatMap(\.text.lines).joined(separator: " ").replacing(" …", with: ""), sentence, "Nothing is left out")
    }

    /// Without blanks there is only one word, so it has to go by the letters.
    func testALongSentenceWithoutBlanksGoesOnWithTheVoice() throws {
        let sentence = String(repeating: "点击右上角的分享按钮然后在弹出的列表里选择导出为文档", count: 5) + "。"
        give(sentence)
        try voice(at: sentence)
        let first = paper.slip?.id
        try voice(at: sentence, past: String(sentence.prefix(100)))
        XCTAssertNotEqual(paper.slip?.id, first)
        XCTAssertNotNil(shown)
    }

    // MARK: Giving way

    func testItGivesWayAtOnceAndStaysAway() async throws {
        give("Open the File menu.", "Then choose Export.")
        try voice(at: "Open the File menu.")
        captions.giveWay()
        XCTAssertNil(shown, "before the mark is there")
        isShowing = true
        captions.look()
        try voice(at: "Then choose Export.")
        XCTAssertNil(shown)
        XCTAssertEqual(clock.sleeping, 0)
        captions.voiceEnded()
        XCTAssertEqual(seen, ["Open the File menu.", ""])
    }

    func testItComesBackOnceEverythingIsGone() async throws {
        give("Open the File menu.", "Then choose Export.")
        captions.giveWay()
        isShowing = true
        try voice(at: "Open the File menu.")
        isShowing = false
        captions.look()
        XCTAssertNil(shown)
        try await pass(500)
        XCTAssertNil(shown)
        try await pass(100)
        XCTAssertEqual(shown, "Open the File menu.", "in the middle of the sentence, because Wisp still talks")
    }

    /// Marks go before a step and come with the next picture. A board makes room for another one.
    func testItDoesNotComeBackForAMoment() async throws {
        give("Open the File menu.")
        captions.giveWay()
        isShowing = true
        try voice(at: "Open the File menu.")
        isShowing = false
        captions.look()
        try await pass(400)
        captions.giveWay()
        isShowing = true
        try await Task.sleep(for: .milliseconds(20))
        XCTAssertEqual(clock.sleeping, 0)
        XCTAssertEqual(seen, [])
    }

    func testTheLastOneGivesWayAsWell() async throws {
        give("Up here.")
        try voice(at: "Up here.")
        captions.voiceEnded()
        captions.giveWay()
        XCTAssertNil(shown)
    }

    // MARK: Before anything is known

    /// "It is up here." and right behind it the line for the circle: a caption for a moment would only flicker.
    func testItWaitsForALineThatDraws() async throws {
        (next, isShowing) = (.unknown, false)
        give("It is up here.")
        try voice(at: "It is up here.")
        XCTAssertNil(shown)
        try await pass(50)
        next = .drawing
        try await pass(50)
        for _ in 0 ..< 4 { try await pass(50) }
        XCTAssertNil(shown)
        captions.giveWay()
        isShowing = true
        next = .unknown
        XCTAssertEqual(seen, [])
        XCTAssertEqual(clock.sleeping, 0)
    }

    /// "There are two of them. The fir" and then the circle: with the plan the rest of a line is up to half a second behind.
    func testItWaitsATouchForAnswersThatStillArrive() async throws {
        next = .words
        give("It is up here.")
        try voice(at: "It is up here.")
        for _ in 0 ..< 4 { try await pass(50) }
        XCTAssertNil(shown)
        try await pass(50)
        XCTAssertEqual(shown, "It is up here.", "after 0.25 s")
        try voice(at: "It is up here.", past: "It is ")
        XCTAssertEqual(seen.count, 1)
    }

    func testItComesUpOnceAllOfTheAnswerIsHere() async throws {
        next = .unknown
        give("It is up here.")
        try voice(at: "It is up here.")
        try await pass(50)
        next = .end
        try await pass(50)
        XCTAssertEqual(shown, "It is up here.")
    }

    /// Claude may think for a while in the middle of an answer.
    func testItWaitsNoLongerThanAMoment() async throws {
        next = .unknown
        give("It is up here.")
        try voice(at: "It is up here.")
        for _ in 0 ..< 6 { try await pass(50) }
        XCTAssertNil(shown)
        try await pass(50)
        XCTAssertEqual(shown, "It is up here.", "after 0.35 s")
    }

    func testALineThatNeverDrawsIsNotWaitedForForever() async throws {
        next = .drawing
        give("It is up here.")
        try voice(at: "It is up here.")
        for _ in 0 ..< 12 { try await pass(50) }
        XCTAssertEqual(shown, "It is up here.")
    }

    // MARK: Pausing, stopping, settings

    func testAPauseHoldsItAndNothingComesUpMeanwhile() async throws {
        give("Open the File menu.", "Then choose Export.")
        try voice(at: "Open the File menu.")
        captions.pause()
        paper.pause()
        try voice(at: "Then choose Export.")
        XCTAssertEqual(shown, "Open the File menu.")
        paper.resume()
        captions.resume()
        XCTAssertEqual(shown, "Then choose Export.")
    }

    func testWhatIsDrawnDuringAPauseCountsAfterIt() async throws {
        give("Open the File menu.")
        try voice(at: "Open the File menu.")
        captions.pause()
        captions.giveWay()
        isShowing = true
        XCTAssertNil(shown)
        captions.resume()
        XCTAssertNil(shown)
        isShowing = false
        captions.look()
        try await pass(600)
        XCTAssertEqual(shown, "Open the File menu.")
    }

    func testStoppingEndsAllOfIt() async throws {
        next = .unknown
        give("Open the File menu.")
        try voice(at: "Open the File menu.")
        captions.forget()
        paper.stop()
        captions.voiceEnded()
        try await Task.sleep(for: .milliseconds(20))
        XCTAssertEqual(clock.sleeping, 0)
        XCTAssertFalse(captions.has("Open the File menu."))
        XCTAssertEqual(seen.filter { !$0.isEmpty }, [])
        (said, next) = ([], .end)
        give("Pick a folder.")
        try voice(at: "Pick a folder.")
        XCTAssertEqual(shown, "Pick a folder.", "The next answer counts from its own first word")
    }

    func testTheSwitchCountsAtOnce() throws {
        give("Open the File menu.", "Then choose Export.")
        isWanted = false
        try voice(at: "Open the File menu.")
        XCTAssertNil(shown)
        XCTAssertFalse(captions.has("Open the File menu."))
        isWanted = true
        captions.look()
        XCTAssertEqual(shown, "Open the File menu.")
        isWanted = false
        captions.look()
        XCTAssertNil(shown)
        try voice(at: "Then choose Export.")
        XCTAssertNil(shown)
    }

    // MARK: Others who say the same

    func testWhatStandsInThePanelNeedsNoCaption() throws {
        give("Open the File menu.", "Then choose Export.", "Pick PDF.")
        try voice(at: "Open the File menu.")
        inPanel = "Open the File menu. Then choose Export. Pick PDF."
        captions.look()
        XCTAssertEqual(shown, "Open the File menu.", "It is not taken away in the middle of a sentence")
        try voice(at: "Then choose Export.")
        XCTAssertNil(shown)
        captions.look()
        XCTAssertNil(shown)
        inPanel = ""
        captions.look()
        XCTAssertEqual(shown, "Then choose Export.", "The panel was closed, and Wisp still talks")
        inPanel = "Open the File menu. Then choose Export. Pick PDF."
        captions.look()
        XCTAssertEqual(shown, "Then choose Export.")
        try voice(at: "Pick PDF.")
        XCTAssertNil(shown)
    }

    func testWhatHangsInTheBubbleHasNoSlip() async throws {
        captions.inBubble = "Hints first is off."
        give("Hints first is off.", "Open the File menu.")
        XCTAssertFalse(captions.has("Hints first is off."), "or the bubble would be left out")
        try voice(at: "Hints first is off.")
        captions.look()
        XCTAssertNil(shown)
        try voice(at: "Open the File menu.")
        XCTAssertEqual(shown, "Open the File menu.")
        captions.forget()
        give("Hints first is off.")
        XCTAssertTrue(captions.has("Hints first is off."), "The next answer may have it on a slip")
    }

    func testItKnowsWhatItSays() throws {
        give("I saved it.", "Shall I send it, too?")
        for words in ["I saved it.", "Shall I send it, too?", "I saved it.\nShall I send it, too?"] { XCTAssertTrue(captions.has(words), words) }
        for words in ["", "Press Esc twice to stop me."] { XCTAssertFalse(captions.has(words), words) }
        isShowing = true
        XCTAssertFalse(captions.has("I saved it."), "Something is drawn, so it will not stand there")
    }

    /// The last word on a task may be the sentence that it began with.
    func testItDoesNotCountWhatHasGoneLongAgo() async throws {
        give("Okay, I am saving it.")
        try voice(at: "Okay, I am saving it.")
        captions.voiceEnded()
        XCTAssertTrue(captions.has("Okay, I am saving it."), "It still stands there")
        try await pass(1500)
        XCTAssertNil(shown)
        XCTAssertFalse(captions.has("Okay, I am saving it."))
        give("It is there now.")
        XCTAssertTrue(captions.has("It is there now."), "It will stand there")
        XCTAssertFalse(captions.has("Okay, I am saving it. It is there now."))
    }
}
