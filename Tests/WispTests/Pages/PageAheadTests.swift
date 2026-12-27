import WispHandsCore
import XCTest
@testable import Wisp

/// The page that waits for a question: whose it is, and that it is not read for nobody.
@MainActor
final class PageAheadTests: PlanTestCase {
    /// Takes its time, and notes when it was told to stop.
    private final class SlowPages: PageReading, @unchecked Sendable {
        private let lock = NSLock()
        private var began = 0, stopped = 0
        var counts: [Int] { lock.withLock { [began, stopped] } }
        private let time: Duration

        init(_ time: Duration) { self.time = time }

        func read(_ wish: PageWish, of owner: PageOwner, at place: CGPoint?, mayAsk: Bool) async -> PageNote {
            lock.withLock { began += 1 }
            do { try await Task.sleep(for: time) } catch { lock.withLock { stopped += 1 } }
            return NotedPages("You have 30 days.").read(wish, of: owner, at: place, mayAsk: mayAsk)
        }
    }

    private func ahead(_ pages: any PageReading, app: WispHandsCore.FrontApp? = nil) -> PageAhead { PageAhead(pages, of: .process(7)) { app } }

    /// It went on reading in the background, a long PDF for many seconds.
    func testAStoppedQuestionStopsTheReading() async throws {
        let pages = SlowPages(.seconds(20)), page = ahead(pages)
        let question = Task { await page.note() }
        try await eventually("it reads") { pages.counts[0] == 1 }
        question.cancel()
        let note = await question.value
        XCTAssertNil(note)
        try await eventually("it has stopped") { pages.counts == [1, 1] }
    }

    /// An early question that is thrown away must not take the page from the real one.
    func testWhoeverStillWaitsGetsThePage() async throws {
        let pages = SlowPages(.milliseconds(150)), page = ahead(pages)
        let early = Task { await page.note() }
        try await eventually("it reads") { pages.counts[0] == 1 }
        let real = Task { await page.note() }
        try await Task.sleep(for: .milliseconds(20))
        early.cancel()
        let note = await real.value
        XCTAssertTrue(try XCTUnwrap(note).text.contains("You have 30 days."))
        let again = await page.note()
        XCTAssertEqual(again, note)
        XCTAssertEqual(pages.counts, [2, 1], "and it is not read once more")
    }

    /// Without the window nobody can notice that they have gone to another tab since.
    func testItIsThePageOfTheWindowThatTheySaw() async {
        let app = WispHandsCore.FrontApp(name: "Safari", bundleID: "com.apple.Safari", window: "Help")
        let known = await ahead(NotedPages("x"), app: app).owner(), unknown = await ahead(NotedPages("x")).owner()
        XCTAssertEqual(known, .app(app))
        XCTAssertEqual(unknown, .process(7))
    }
}
