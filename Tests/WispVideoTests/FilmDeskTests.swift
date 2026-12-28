import WispVisuals
import XCTest
@testable import WispVideo

@MainActor
final class FilmDeskTests: XCTestCase {
    /// Says what it is told, and then waits until it is cancelled or ends.
    private struct Fake: VideoMaker {
        let says: [VideoProgress]
        var ends = true

        func progress(of _: VideoOrder) -> AsyncStream<VideoProgress> {
            AsyncStream { stream in
                says.forEach { stream.yield($0) }
                if ends { stream.finish() }
            }
        }
    }

    private func order() throws -> VideoOrder { VideoOrder(try scene(Answer.slide), title: "Dot") }

    private func wait(until isTrue: () -> Bool) async throws {
        for _ in 0 ..< 200 where !isTrue() { try await Task.sleep(for: .milliseconds(5)) }
        XCTAssertTrue(isTrue())
    }

    func testItShowsHowFarAFilmIs() async throws {
        let (desk, order) = (FilmDesk(), try order())
        desk.make(order, with: Fake(says: [.making(0.4)], ends: false))
        XCTAssertEqual(desk.films[order.id], .making(0))
        try await wait { desk.films[order.id] == .making(0.4) }
        XCTAssertTrue(desk.isMaking(order.id))
    }

    func testCancelIsSeenAtOnce() async throws {
        let (desk, order) = (FilmDesk(), try order())
        desk.make(order, with: Fake(says: [.making(0.4)], ends: false))
        desk.cancel(order.id)
        XCTAssertNil(desk.films[order.id])
        try await Task.sleep(for: .milliseconds(20))
        XCTAssertNil(desk.films[order.id])
        // And the same board can be filmed again.
        desk.make(order, with: Fake(says: [.making(0.1)], ends: false))
        try await wait { desk.films[order.id] == .making(0.1) }
    }

    func testAskingTwiceMakesOneFilm() async throws {
        let (desk, order) = (FilmDesk(), try order())
        desk.make(order, with: Fake(says: [.making(0.4)], ends: false))
        try await wait { desk.films[order.id] == .making(0.4) }
        desk.make(order, with: Fake(says: [.making(0)], ends: false))
        XCTAssertEqual(desk.films[order.id], .making(0.4))
    }

    func testTheResultStaysForAWhileAndIsHandedOn() async throws {
        let (desk, order, url) = (FilmDesk(shownFor: .milliseconds(60)), try order(), URL(filePath: "/tmp/a.mp4"))
        var ended: [VideoProgress] = []
        desk.onEnd = { ended.append($1) }
        desk.make(order, with: Fake(says: [.done(url)]))
        try await wait { desk.films[order.id] == .done(url) }
        XCTAssertFalse(desk.isMaking(order.id))
        XCTAssertEqual(ended, [.done(url)])
        try await wait { desk.films[order.id] == nil }
    }

    func testAMakerThatEndsWithoutAWordHasFailed() async throws {
        let (desk, order) = (FilmDesk(), try order())
        desk.make(order, with: Fake(says: [.making(0.5)]))
        try await wait { if case .failed? = desk.films[order.id] { true } else { false } }
    }
}
