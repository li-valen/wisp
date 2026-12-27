import CoreGraphics
import Foundation
import LiveWatchCore
import LiveWatchFakes
import XCTest

final class ChangeWatchTests: ChangeWatchTestCase {
    // MARK: - What changed

    func testAChangeIsWhereAndWhenItHappened() async {
        let step = await beginWatching()
        let before = await watch.change(on: 1, since: step)
        XCTAssertNil(before)
        await clock.advance(by: .milliseconds(40))
        let first = clock.now
        show(page.painting(button, shade: 0))
        await clock.advance(by: .milliseconds(40))
        show(page.painting(button, shade: 0).painting(area(200, 100, 9, 9), shade: 255))
        let change = await watch.change(on: 1, since: step)
        XCTAssertEqual(change?.areas, [button, area(200, 100, 9, 9)])
        XCTAssertEqual(change?.firstAt, first)
        XCTAssertEqual(change?.lastAt, clock.now)
        let after = await watch.change(on: 1, since: clock.now)
        XCTAssertNil(after)
    }

    func testWhatHasChangedBackCounts() async {
        let step = await beginWatching()
        for picture in [page.painting(button, shade: 0), page] {
            await clock.advance(by: .milliseconds(40))
            show(picture)
        }
        let change = await watch.change(on: 1, since: step)
        XCTAssertEqual(change?.areas, [button])
    }

    func testAFadeCountsAlthoughNoStepOfItDoes() async {
        let step = await beginWatching()
        for shade in stride(from: 5, through: 60, by: 5) {
            await clock.advance(by: .milliseconds(33))
            show(.madeUp(width: 320, height: 200) { x, y in
                self.button.contains(x: x, y: y) ? UInt8(max(Int(self.page[x, y]) - shade, 0)) : self.page[x, y]
            })
        }
        let change = await watch.change(on: 1, since: step)
        XCTAssertNotNil(change)
        XCTAssertEqual(change.map { button.contains($0.box) }, true)
    }

    func testAnotherSizeIsNewAllOver() async {
        let step = await beginWatching()
        let large = LiveDisplay(id: 1, pixelWidth: 400, pixelHeight: 300, frame: CGRect(x: 0, y: 0, width: 800, height: 600))
        await clock.advance(by: .milliseconds(40))
        show(.speckled(width: 400, height: 300), on: large)
        let change = await watch.change(on: 1, since: step)
        XCTAssertEqual(change?.areas, [large.bounds])
        let longAgo = await watch.change(on: 1, since: clock.start - .seconds(1))
        XCTAssertEqual(longAgo?.areas, [large.bounds], "all of the picture is all of the new one")
    }

    func testEverythingIsNewWhereItWasNotWatching() async {
        let whole = LiveDisplay.madeUp().bounds
        show(page)
        let early = await watch.change(on: 1, since: clock.now)
        XCTAssertEqual(early?.areas, [whole], "before it began")
        let step = await beginWatching()
        let longAgo = await watch.change(on: 1, since: clock.start - .seconds(1))
        XCTAssertEqual(longAgo?.areas, [whole], "before the first picture")
        let unknown = await watch.change(on: 9, since: step)
        XCTAssertEqual(unknown?.areas.first?.contains(area(0, 0, 8000, 8000)), true, "a display nobody knows the size of")
        feed.unplug(1)
        let gone = await watch.change(on: 1, since: step)
        XCTAssertNotNil(gone, "a display that is gone")
    }

    // MARK: - Quiet

    /// The stream sends a picture every 33 ms at most, so before two could have come, nothing new says nothing.
    func testNothingNewCountsOnceTwoPicturesCouldHaveShownIt() async throws {
        let step = await beginWatching()
        for end in [Duration.milliseconds(600), .milliseconds(20)] {
            let asked = clock.now
            let answer = ChangeAnswer(clock) { [watch] in
                try await watch.quiet(for: .milliseconds(20), since: asked, until: asked + end)
            }
            try await clock.waitForSleepers(1)
            let expected = min(WatchTiming.still, end)
            await clock.advance(by: expected - .milliseconds(1))
            XCTAssertNil(answer.at)
            await clock.advance(by: .milliseconds(1))
            let isQuiet = try await answer.value()
            XCTAssertTrue(isQuiet)
            XCTAssertEqual(answer.at, asked + expected, "never past the end")
        }
        let later = try await atOnce { [watch] in
            try await watch.quiet(for: .milliseconds(60), since: step, until: step + .milliseconds(600))
        }
        XCTAssertTrue(later)
    }

    /// The page was moving when it was asked, and the next picture is still on its way.
    func testMotionThatNoPictureHasShownYetIsWaitedFor() async throws {
        _ = await beginWatching()
        show(.speckled(seed: 2))
        let step = clock.now
        let answer = ChangeAnswer(clock) { [watch] in
            try await watch.quiet(for: .milliseconds(67), since: step, until: step + .milliseconds(200))
        }
        try await clock.waitForSleepers(1)
        for frame in 1...4 {
            await clock.advance(by: .milliseconds(30))
            show(.speckled(seed: 2 + frame))
            try await watch.waitForQuestions(1, on: clock)
        }
        await clock.advance(by: .milliseconds(67))
        _ = try await answer.value()
        XCTAssertEqual(answer.at, step + .milliseconds(187), "67 after the last picture that moved")
    }

    func testWithoutPicturesItIsQuietAtOnce() async throws {
        let isQuiet = try await atOnce { [watch, clock] in
            try await watch.quiet(for: .milliseconds(60), since: clock.now, until: clock.now + .seconds(1))
        }
        XCTAssertTrue(isQuiet)
    }

    func testItIsQuietOnceTheLastChangeIsLongEnoughAgo() async throws {
        let step = await beginWatching()
        await clock.advance(by: .milliseconds(10))
        show(page.painting(button, shade: 0))
        let answer = ChangeAnswer(clock) { [watch] in
            try await watch.quiet(for: .milliseconds(60), since: step, until: step + .seconds(1))
        }
        try await clock.waitForSleepers(1)
        await clock.advance(by: .milliseconds(30))
        show(page)  // starts the time again
        try await watch.waitForQuestions(1, on: clock)
        await clock.advance(by: .milliseconds(59))
        XCTAssertNil(answer.at)
        await clock.advance(by: .milliseconds(1))
        let isQuiet = try await answer.value()
        XCTAssertTrue(isQuiet)
        XCTAssertEqual(answer.at, step + .milliseconds(100))
        let later = try await atOnce { [watch] in
            try await watch.quiet(for: .milliseconds(60), since: step, until: step + .seconds(1))
        }
        XCTAssertTrue(later, "long enough ago already")
    }

    func testAPageThatNeverSettlesOnlyCostsTheTimeUntilTheEnd() async throws {
        let step = await beginWatching()
        let end = step + .milliseconds(600)
        await clock.advance(by: .milliseconds(20))
        show(.speckled(seed: 100))
        let answer = ChangeAnswer(clock) { [watch] in
            try await watch.quiet(for: .milliseconds(60), since: step, until: end)
        }
        try await clock.waitForSleepers(1)
        for frame in 0..<28 {
            await clock.advance(by: .milliseconds(20))
            show(.speckled(seed: frame))
            try await watch.waitForQuestions(1, on: clock)
        }
        XCTAssertNil(answer.at)
        await clock.advance(by: .milliseconds(20))
        let isQuiet = try await answer.value()
        XCTAssertFalse(isQuiet)
        XCTAssertEqual(answer.at, end)
        let after = try await atOnce { [watch] in try await watch.quiet(for: .milliseconds(60), since: step, until: end) }
        XCTAssertFalse(after, "at once when the end has passed")
    }

    func testACursorThatBeganToBlinkAfterTheStepHoldsNobodyUpForLong() async throws {
        let step = await beginWatching()
        let cursor = page.painting(area(100, 50, 2, 18), shade: 0)
        for blink in 0..<4 {
            await clock.advance(by: .milliseconds(530))
            show(blink.isMultiple(of: 2) ? cursor : page)
        }
        let asked = clock.now
        let answer = ChangeAnswer(clock) { [watch] in
            try await watch.quiet(for: .milliseconds(300), since: step, until: step + .seconds(10))
        }
        try await clock.waitForSleepers(1)
        await clock.advance(by: .milliseconds(300))
        let isQuiet = try await answer.value()
        XCTAssertTrue(isQuiet)
        XCTAssertEqual(answer.at, asked + .milliseconds(300), "between two blinks")
    }

    func testAVideoHoldsNobodyUp() async throws {
        show(page)
        await watch.begin()
        let video = area(180, 90, 96, 64)
        for frame in 0..<120 {
            await clock.advance(by: .milliseconds(33))
            show(page.pasting(.speckled(width: 96, height: 64, seed: frame), x: video.x, y: video.y))
        }
        let step = clock.now
        for frame in 200..<205 {
            await clock.advance(by: .milliseconds(33))
            show(page.pasting(.speckled(width: 96, height: 64, seed: frame), x: video.x, y: video.y))
        }
        let isQuiet = try await atOnce { [watch] in
            try await watch.quiet(for: .milliseconds(60), since: step, until: step + .seconds(5))
        }
        XCTAssertTrue(isQuiet)
        XCTAssertEqual(clock.now, step + .milliseconds(165), "without waiting")
        let change = await watch.change(on: 1, since: step)
        XCTAssertNil(change)
        show(page.pasting(.speckled(width: 96, height: 64, seed: 300), x: video.x, y: video.y).painting(button, shade: 0))
        let sign = try await atOnce { [watch] in try await watch.appearance(since: step, until: step + .seconds(5)) }
        XCTAssertEqual(sign?.areas, [button])
    }

    func testACursorIsKnownOnceItHasBlinkedForThreeSeconds() async throws {
        show(page)
        await watch.begin()
        let cursor = area(100, 50, 2, 18)
        for blink in 0..<8 {
            await clock.advance(by: .milliseconds(530))
            show(blink.isMultiple(of: 2) ? page.painting(cursor, shade: 0) : page)
            let cursors = await watch.cursors(on: 1)
            XCTAssertEqual(cursors.contains { $0.contains(cursor) }, blink > 4, "after blink \(blink)")
            XCTAssertFalse(cursors.contains { $0.contains(area(100, 50, 6, 18)) }, "a letter is none")
        }
        let elsewhere = await watch.cursors(on: 2)
        XCTAssertEqual(elsewhere, [])
    }

    // MARK: - Something appears

    func testAnAppearanceIsReportedAsSoonAsItIsThere() async throws {
        let step = await beginWatching()
        let answer = ChangeAnswer(clock) { [watch] in
            try await watch.appearance(since: step, until: step + .milliseconds(150))
        }
        try await clock.waitForSleepers(1)
        await clock.advance(by: .milliseconds(80))
        XCTAssertNil(answer.at)
        show(page.painting(button, shade: 0))
        let sign = try await answer.value()
        XCTAssertEqual(sign?.areas, [button])
        XCTAssertEqual(answer.at, step + .milliseconds(80))
        await clock.advance(by: .milliseconds(20))
        show(page)
        let again = try await atOnce { [watch] in
            try await watch.appearance(since: step, until: step + .milliseconds(150))
        }
        XCTAssertEqual(again?.firstAt, step + .milliseconds(80), "the first one, at once")
    }

    func testNoAppearanceByTheEnd() async throws {
        let step = await beginWatching()
        let answer = ChangeAnswer(clock) { [watch] in
            try await watch.appearance(since: step, until: step + .milliseconds(150))
        }
        try await clock.waitForSleepers(1)
        await clock.advance(by: .milliseconds(150))
        let sign = try await answer.value()
        XCTAssertNil(sign)
        XCTAssertEqual(answer.at, step + .milliseconds(150))
        await clock.advance(by: .milliseconds(10))
        show(.plain())
        let late = try await atOnce { [watch] in try await watch.appearance(since: step, until: step + .milliseconds(150)) }
        XCTAssertNil(late, "what comes after the end is too late, however late one asks")
    }

    // MARK: - One place

    func testOnePlaceCanBeQuietWhileTheRestIsNot() async throws {
        let step = await beginWatching()
        await clock.advance(by: .milliseconds(10))
        show(page.painting(button, shade: 0))
        let end = step + .milliseconds(500)
        let other = area(200, 100, 50, 50)
        let answer = ChangeAnswer(clock) { [watch, button] in
            try await watch.quiet(in: button, of: 1, for: .milliseconds(60), since: step, until: end)
        }
        try await clock.waitForSleepers(1)
        await clock.advance(by: .milliseconds(58))
        let elsewhere = try await atOnce { [watch] in
            try await watch.quiet(in: other, of: 1, for: .milliseconds(60), since: step, until: end)
        }
        XCTAssertTrue(elsewhere)
        XCTAssertNil(answer.at)
        await clock.advance(by: .milliseconds(2))
        let isQuiet = try await answer.value()
        XCTAssertTrue(isQuiet)
        XCTAssertEqual(answer.at, step + .milliseconds(70))
    }

    func testAnAppearanceSomewhereElseIsNotTheExpectedOne() async throws {
        let step = await beginWatching()
        let menu = area(100, 0, 80, 90)
        let answer = ChangeAnswer(clock) { [watch] in
            try await watch.appearance(in: menu, of: 1, since: step, until: step + .seconds(1))
        }
        try await clock.waitForSleepers(1)
        await clock.advance(by: .milliseconds(33))
        show(page.painting(button, shade: 0))
        try await watch.waitForQuestions(1, on: clock)
        await clock.advance(by: .milliseconds(33))
        XCTAssertNil(answer.at)
        show(page.painting(button, shade: 0).painting(menu, shade: 250))
        let sign = try await answer.value()
        XCTAssertEqual(sign?.firstAt, step + .milliseconds(66))
        let other = try await atOnce { [watch] in
            try await watch.appearance(in: menu, of: 2, since: step, until: step + .seconds(1))
        }
        XCTAssertNil(other, "a display that is not watched holds nobody up")
    }

    func testTheLastChangeOfAllDisplays() async throws {
        let side = LiveDisplay.madeUp(id: 2, x: 480)
        feed.connect([.madeUp(), side])
        show(page, on: side)
        let step = await beginWatching()
        let none = await watch.lastChange(since: step)
        XCTAssertNil(none)
        await clock.advance(by: .milliseconds(33))
        show(page.painting(button, shade: 0), on: side)
        await clock.advance(by: .milliseconds(33))
        show(page.painting(button, shade: 0))
        await clock.advance(by: .milliseconds(100))
        let last = await watch.lastChange(since: step)
        XCTAssertEqual(last, step + .milliseconds(66))
        let later = await watch.lastChange(since: step + .milliseconds(66))
        XCTAssertNil(later)
    }

    // MARK: - Cancelling

    func testCancellingThrows() async throws {
        let step = await beginWatching()
        await clock.advance(by: .milliseconds(1))
        show(.plain())
        let waits: [@Sendable () async throws -> Void] = [
            { [watch] in _ = try await watch.quiet(for: .seconds(1), since: step, until: step + .seconds(9)) },
            { [watch] in _ = try await watch.appearance(since: step + .seconds(1), until: step + .seconds(9)) },
        ]
        for wait in waits {
            let during = ChangeAnswer(clock, wait)
            try await clock.waitForSleepers(1)
            during.cancel()
            let before = ChangeAnswer(clock) {
                withUnsafeCurrentTask { $0?.cancel() }
                try await wait()
            }
            for answer in [during, before] {
                do {
                    try await answer.value()
                    XCTFail("a cancelled question has to throw")
                } catch {
                    XCTAssertTrue(error is CancellationError, "\(error)")
                }
            }
        }
    }
}
