import WispCanvas
import WispCore
import XCTest
@testable import Wisp

/// Which thing the companion draws when, going by the voice alone.
final class PenQueueTests: XCTestCase {
    private let start = Date(timeIntervalSinceReferenceDate: 0)
    private let layer = UUID()

    private func at(_ seconds: Double) -> Date { start.addingTimeInterval(seconds) }
    private func mark(_ index: Int) -> PenQueue.Job.Kind { .mark(layer, index) }

    /// "One two" has 6 letters, and "three four" 9.
    private func queue() -> PenQueue {
        var queue = PenQueue()
        queue.says("One, two. ")
        queue.adds(mark(0))
        queue.says("Three four.")
        queue.adds(mark(1))
        queue.adds(mark(2))
        queue.says("Five!")
        return queue
    }

    private func begun(_ step: PenQueue.Step) -> (PenQueue.Job, PenQueue.Haste)? { if case let .begin(job, haste) = step { (job, haste) } else { nil } }

    func testAMarkWaitsForItsOwnSentence() throws {
        let queue = queue()
        XCTAssertEqual(queue.letters, 19)
        for voice in 0 ... 5 { XCTAssertEqual(queue.next(voice: voice, at: start), .none, "\(voice)") }
        let (job, haste) = try XCTUnwrap(begun(queue.next(voice: 6, at: start)))
        XCTAssertEqual(job, .init(place: 6, kind: mark(0)))
        XCTAssertEqual(haste, .first)
        // They wait for it, so the way there is short, and the line itself as calm as any.
        XCTAssertLessThanOrEqual(haste.flight, 0.28)
        XCTAssertEqual(haste.stroke, PenQueue.Haste.none.stroke)
    }

    func testTwoForOneSentenceComeOneAfterTheOther() throws {
        var queue = queue()
        queue.begins(try XCTUnwrap(begun(queue.next(voice: 6, at: start))).0, until: at(0.8))
        XCTAssertEqual(queue.next(voice: 14, at: at(1)), .none)
        queue.begins(try XCTUnwrap(begun(queue.next(voice: 15, at: at(2)))).0, until: at(2.8))
        XCTAssertEqual(queue.next(voice: 18, at: at(2.5)), .wait, "the pen is busy")
        XCTAssertEqual(queue.next(voice: 18, at: at(3)), .wait, "the label is read")
        XCTAssertEqual(try XCTUnwrap(begun(queue.next(voice: 18, at: at(3.7)))).0.kind, mark(2))
    }

    /// The voice does not wait for the pen. Nothing is left out for that, it only gets quicker.
    func testTheVoiceIsNeverKeptWaitingAndNoMarkIsSkipped() throws {
        var queue = queue()
        queue.begins(try XCTUnwrap(begun(queue.next(voice: 6, at: start))).0, until: at(0.8))
        XCTAssertEqual(queue.next(voice: 15, at: at(0.3)), .hurry)
        XCTAssertEqual(queue.hurries(at: at(0.3)), at(0.3 + PenQueue.Pace.hurry))
        XCTAssertEqual(queue.next(voice: 15, at: at(0.4)), .wait)
        let (second, haste) = try XCTUnwrap(begun(queue.next(voice: 15, at: at(0.55))))
        XCTAssertEqual(second.kind, mark(1))
        XCTAssertEqual(haste, .some)
        XCTAssertLessThan(haste.flight, PenQueue.Haste.none.flight)
    }

    func testWhatTheVoiceHasPassedComesInAMoment() throws {
        let (job, haste) = try XCTUnwrap(begun(queue().next(voice: 18, at: start)))
        XCTAssertEqual(job.kind, mark(0), "in order, and none is left out")
        XCTAssertEqual(haste, .most)
        XCTAssertLessThan(haste.flight + haste.stroke, 0.3)
    }

    /// The sound failed, or the voice was quicker than the pen. Then there is time.
    func testOnceTheVoiceIsDoneTheRestComesCalmly() throws {
        var (queue, now, drawn) = (queue(), 0.0, [PenQueue.Job]())
        while !queue.isEmpty, now < 10 {
            if let (job, haste) = begun(queue.next(voice: nil, at: at(now))) {
                XCTAssertEqual(haste, drawn.isEmpty ? .first : .none)
                drawn += [job]
                queue.begins(job, until: at(now + 0.8))
            }
            now += 0.05
        }
        XCTAssertEqual(drawn.map(\.kind), [mark(0), mark(1), mark(2)])
        XCTAssertGreaterThan(now, 3)
    }

    /// "It is up here." and then the line for it: nothing follows that it could belong to.
    func testWhatComesLastBelongsToTheLastWords() throws {
        var queue = PenQueue()
        queue.says("First.")
        queue.adds(mark(0))
        queue.says("It is up here.")
        queue.adds(mark(1))
        XCTAssertEqual(queue.ends(), 5)
        XCTAssertEqual(queue.waiting.map(\.place), [5, 5])
        XCTAssertNil(queue.ends().map { $0 == 15 ? $0 : nil } ?? nil)
        var silent = PenQueue()
        silent.adds(mark(0))
        XCTAssertNil(silent.ends())
        XCTAssertNotNil(begun(silent.next(voice: 0, at: start)), "Without a word it is there at once")
    }

    /// Four lines of one drawing. There is no label to read between them, and all four belong to one sentence of four seconds.
    func testLinesWithoutLabelsFollowEachOtherAtOnce() throws {
        var (queue, now, drawn) = (PenQueue(), 0.0, 0)
        queue.says("First.")
        for index in 0 ..< 4 { queue.adds(mark(index)) }
        queue.says("Slide the same four triangles into two rectangles.")
        while !queue.isEmpty, now < 10 {
            if let (job, haste) = begun(queue.next(voice: 20, at: at(now))) {
                if drawn > 0 { XCTAssertLessThan(haste.flight, PenQueue.Haste.none.flight) }
                drawn += 1
                queue.begins(job, until: at(now + haste.flight + haste.stroke), hasLabel: false)
            }
            now += 0.04
        }
        XCTAssertEqual(drawn, 4)
        XCTAssertLessThan(now, 3.6)
    }

    func testTheWordsOfAPlaceAreKnownOnceTheirSentenceIsWhole() {
        var queue = PenQueue()
        queue.adds(mark(0))
        queue.says("It costs 4.5")
        XCTAssertNil(queue.words(at: 0))
        queue.says(" euros. And")
        XCTAssertEqual(queue.words(at: 0), "It costs 4.5 euros. And")
        queue.says(" more")
        queue.adds(mark(1))
        let second = queue.letters
        XCTAssertNil(queue.words(at: second))
        queue.says("Then this")
        XCTAssertNil(queue.words(at: second))
        XCTAssertEqual(queue.words(at: 0), "It costs 4.5 euros. And more", "A later stretch has nothing to do with it")
        _ = queue.ends()
        XCTAssertEqual(queue.words(at: second), "Then this")
    }

    // MARK: Other ways to come

    func testWhatIsTakenBackComesFirstOnceMore() throws {
        var queue = queue()
        XCTAssertNil(queue.takesBack())
        let (job, _) = try XCTUnwrap(begun(queue.next(voice: 15, at: start)))
        queue.begins(job, until: at(0.8))
        XCTAssertEqual(queue.takesBack(), job)
        XCTAssertNil(queue.takesBack(), "only once")
        XCTAssertEqual(try XCTUnwrap(begun(queue.next(voice: 15, at: at(0.2)))).0, job, "at once, because the pen is free")
        XCTAssertEqual(queue.waiting.count, 3)
    }

    /// Something that belongs to the words of what was begun last does not wait for others.
    func testWhatComesNowComesFirst() throws {
        var queue = queue()
        queue.begins(try XCTUnwrap(begun(queue.next(voice: 6, at: start))).0, until: start, hasLabel: false)
        queue.addsNow(mark(7))
        let (job, _) = try XCTUnwrap(begun(queue.next(voice: 6, at: at(0.01))))
        XCTAssertEqual(job, .init(place: 6, kind: mark(7)))
    }

    /// For captions, which stay away then.
    func testWhatIsDueWithTheseWords() {
        var queue = PenQueue()
        queue.says("One, two. ")
        queue.adds(.wipe)
        XCTAssertFalse(queue.hasDue(voice: 6), "Nothing comes with that")
        queue.adds(mark(0))
        XCTAssertFalse(queue.hasDue(voice: 5))
        XCTAssertTrue(queue.hasDue(voice: 6))
        XCTAssertTrue(queue.hasDue(voice: nil), "The voice is done, and it still comes")
        XCTAssertTrue(queue.hasDrawnLast, "It belongs to those words if nothing follows")
        XCTAssertEqual(queue.ends(), 0)
        XCTAssertFalse(queue.hasDrawnLast)
        XCTAssertTrue(queue.hasDue(voice: 5))
        queue.clears()
        XCTAssertFalse(queue.hasDue(voice: nil))
    }

    /// "I'll copy it when it is all there." has 25 letters, and the voice was given the first sentence by then.
    func testWordsInBetweenMoveWhatComesAfterThem() throws {
        var queue = queue()
        queue.hears(aside: 25, after: 6)
        XCTAssertEqual(queue.waiting.map(\.place), [31, 40, 40])
        XCTAssertEqual(queue.letters, 44)
        XCTAssertEqual(queue.next(voice: 30, at: start), .none)
        XCTAssertNotNil(begun(queue.next(voice: 31, at: start)))
        XCTAssertEqual(queue.words(at: 31), "Three four.")
        queue.hears(aside: 10, after: 44)
        XCTAssertEqual(queue.waiting.map(\.place), [31, 40, 40], "What came before stays")
        queue.adds(mark(3))
        XCTAssertEqual(queue.waiting.last?.place, 54, "and what comes later is later")
    }
}
