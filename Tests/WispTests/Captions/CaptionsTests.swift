import WispCore
import XCTest
@testable import Wisp

/// When the words of the voice stand beside the ember, and when they give way, on a clock that only the test moves.
@MainActor
final class CaptionsTests: XCTestCase {
    private var clock = ManualClock()
    private var paper = WrittenVoice()
    private var captions: Captions!
    private var said: [String] = []
    private var isWanted = true, isShowing = false, next = Captions.NextLine.words, inPanel = ""
    /// Everything that stood there, in order, and "" for nothing.
    private var seen: [String] = []
    private var watch: Any?
    private var shown: String? { paper.slip?.text.lines.joined(separator: " ") }

    override func setUp() async throws {
        (clock, paper, said, seen) = (ManualClock(), WrittenVoice(), [], [])
        (isWanted, isShowing, next, inPanel) = (true, false, .words, "")
        paper.clock = clock
        captions = Captions(on: paper)
        captions.isWanted = { [unowned self] in isWanted }
        captions.isShowing = { [unowned self] in isShowing }
        captions.nextLine = { [unowned self] in next }
        captions.isInPanel = { [unowned self] in !inPanel.isEmpty && inPanel.hasWords(of: $0) }
        watch = paper.$slip.dropFirst().sink { [unowned self] in seen += [$0?.text.lines.joined(separator: " ") ?? ""] }
    }

    private func give(_ sentences: String...) {
        said += sentences
        sentences.forEach(captions.add)
    }

    /// The voice is at this sentence, and so far into it.
    private func voice(at sentence: String, past part: String = "") throws {
        let index = try XCTUnwrap(said.firstIndex(of: sentence))
        captions.hears(Array(said[index...]), after: part, breath: BreathGroups.longest)
    }

    private func pass(_ milliseconds: Int) async throws {
        try await until("somebody waits") { clock.sleeping > 0 }
        clock.advance(by: .milliseconds(milliseconds))
        for _ in 0 ..< 20 { await Task.yield() }
        try await Task.sleep(for: .milliseconds(5))
    }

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

    func testItComesUpOnceTheNextWordsAreHere() async throws {
        next = .unknown
        give("It is up here.")
        try voice(at: "It is up here.")
        try await pass(50)
        next = .words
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
        (said, next) = ([], .words)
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
        inPanel = ""
        captions.look()
        XCTAssertNil(shown)
        try voice(at: "Pick PDF.")
        XCTAssertEqual(shown, "Pick PDF.", "The panel was closed")
    }

    func testItKnowsWhatItSays() throws {
        give("I saved it.", "Shall I send it, too?")
        for words in ["I saved it.", "Shall I send it, too?", "I saved it.\nShall I send it, too?"] { XCTAssertTrue(captions.has(words), words) }
        for words in ["", "Press Esc twice to stop me."] { XCTAssertFalse(captions.has(words), words) }
        isShowing = true
        XCTAssertFalse(captions.has("I saved it."), "Something is drawn, so it will not stand there")
    }
}
