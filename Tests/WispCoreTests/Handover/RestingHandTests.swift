import os
import WispCore
import XCTest

/// A clock that is always as late as somebody sleeps, and a pointer that moves at given times.
final class ManualClock: Clock, @unchecked Sendable {
    struct Instant: InstantProtocol {
        var time: Duration = .zero
        func advanced(by duration: Duration) -> Instant { Instant(time: time + duration) }
        func duration(to other: Instant) -> Duration { other.time - time }
        static func < (one: Instant, other: Instant) -> Bool { one.time < other.time }
    }

    private let time = OSAllocatedUnfairLock(initialState: Instant())
    var now: Instant { time.withLock { $0 } }
    let minimumResolution: Duration = .zero

    func sleep(until deadline: Instant, tolerance: Duration?) async throws {
        try Task.checkCancellation()
        time.withLock { $0 = max($0, deadline) }
    }
}

final class RestingHandTests: XCTestCase {
    private let clock = ManualClock()

    /// How long the wait takes when the pointer moves at these times, in milliseconds after the click.
    private func wait(moves: [Int]) async throws -> Duration {
        let clock = clock
        let start = clock.now
        try await RestingHand.wait(on: clock) {
            let passed = start.duration(to: clock.now)
            let last = moves.map { Duration.milliseconds($0) }.last { $0 <= passed } ?? .zero
            return passed - last
        }
        return start.duration(to: clock.now)
    }

    func testARestingPointerIsWaitedForAQuarterOfASecond() async throws {
        let time = try await wait(moves: [0])
        XCTAssertEqual(time, .milliseconds(250))
    }

    func testAPointerThatStillMovesALittleRestsAfterItsLastMove() async throws {
        let time = try await wait(moves: [0, 90, 180, 310])
        XCTAssertEqual(time, .milliseconds(560))
    }

    func testAPointerThatKeepsMovingIsOnlyWaitedForSoLong() async throws {
        let time = try await wait(moves: Array(stride(from: 0, to: 5000, by: 10)))
        XCTAssertEqual(time, .milliseconds(1500))
    }

    func testAPointerThatHasRestedLongEnoughCostsNothing() async throws {
        let before = clock.now
        try await RestingHand.wait(on: clock) { .seconds(2) }
        XCTAssertEqual(before, clock.now)
    }

    func testBeingCancelledEndsTheWait() async {
        let work = Task { [clock] in
            withUnsafeCurrentTask { $0?.cancel() }
            try await RestingHand.wait(on: clock) { .zero }
        }
        let result = await work.result
        XCTAssertThrowsError(try result.get())
    }

    // MARK: In front of the first step

    private struct Reading {
        var text = ""
        var waits = 0
        var isOpen = false
    }

    /// Reads a reply in pieces. Returns what came through while the hand was still moving, all of it, and how often it waited.
    private func read(_ pieces: [String]) async throws -> (before: String, all: String, waits: Int) {
        let reading = OSAllocatedUnfairLock(initialState: Reading())
        let stream = AsyncThrowingStream<String, Error> { continuation in
            pieces.forEach { continuation.yield($0) }
            continuation.finish()
        }
        let held = RestingHand.hold(stream, before: "@do7k", until: {
            reading.withLock { $0.waits += 1 }
            while !reading.withLock({ $0.isOpen }) { try await Task.sleep(for: .milliseconds(1)) }
        })
        let work = Task {
            for try await piece in held { reading.withLock { $0.text += piece } }
        }
        try await Task.sleep(for: .milliseconds(30))
        let before = reading.withLock { $0.text }
        reading.withLock { $0.isOpen = true }
        try await work.value
        return reading.withLock { (before, $0.text, $0.waits) }
    }

    func testWordsGoOnAtOnceAndOnlyTheFirstStepWaits() async throws {
        let words = "Sure, one PDF.\n@dot \"a\" 1 2\n"
        let reply = words + "@do7k click e1\n@do7k click e2\n@do7k done \"There.\""
        for length in 1...12 {
            let pieces = stride(from: 0, to: reply.count, by: length).map { String(reply.dropFirst($0).prefix(length)) }
            let (before, all, waits) = try await read(pieces)
            XCTAssertEqual(before, words, "pieces of \(length)")
            XCTAssertEqual(all, reply, "pieces of \(length)")
            XCTAssertEqual(waits, 1)
        }
    }

    func testAReplyWithoutAStepIsNotHeldAndNothingOfItIsLost() async throws {
        for pieces in [["I can't see it. Write to a@", "do7", "."], ["Half a line @d"], []] {
            let (before, all, waits) = try await read(pieces)
            XCTAssertEqual(all, pieces.joined())
            XCTAssertEqual(before, all)
            XCTAssertEqual(waits, 0)
        }
    }

    func testAnErrorComesThrough() async {
        struct Lost: Error {}
        let stream = AsyncThrowingStream<String, Error> { continuation in
            continuation.yield("Sure.")
            continuation.finish(throwing: Lost())
        }
        var text = ""
        do {
            for try await piece in RestingHand.hold(stream, before: "@do", until: {}) { text += piece }
            XCTFail("The error was lost")
        } catch { XCTAssertTrue(error is Lost) }
        XCTAssertEqual(text, "Sure.")
    }

    func testDroppingTheStreamStopsClaude() async throws {
        let isCut = expectation(description: "Claude was stopped")
        let stream = AsyncThrowingStream<String, Error> { continuation in
            continuation.onTermination = { if case .cancelled = $0 { isCut.fulfill() } }
            continuation.yield("Sure.")
        }
        do {
            var held = RestingHand.hold(stream, before: "@do", until: {}).makeAsyncIterator()
            let first = try await held.next()
            XCTAssertEqual(first, "Sure.")
        }
        await fulfillment(of: [isCut], timeout: 2)
    }
}
