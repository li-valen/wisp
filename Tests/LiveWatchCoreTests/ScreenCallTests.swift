import LiveWatchCore
import os
import XCTest

final class ScreenCallTests: XCTestCase {
    private struct Broken: Error {}
    private let waiting = OSAllocatedUnfairLock<CheckedContinuation<Int, Never>?>(initialState: nil)

    private func neverAnswers() async -> Int { await withCheckedContinuation { go in waiting.withLock { $0 = go } } }

    func testItHandsOnTheAnswerAndTheError() async throws {
        let answer = try await ScreenCall.answer { 7 }
        XCTAssertEqual(answer, 7)
        do {
            try await ScreenCall.answer { throw Broken() }
            XCTFail("It has failed")
        } catch { XCTAssertTrue(error is Broken) }
    }

    func testWhoeverIsCancelledDoesNotWait() async throws {
        let late = expectation(description: "the late answer is put away")
        let task = Task { [self] in try await ScreenCall.answer(late: { if $0 == 3 { late.fulfill() } }) { await self.neverAnswers() } }
        while waiting.withLock({ $0 == nil }) { try await Task.sleep(for: .milliseconds(2)) }
        task.cancel()
        do {
            _ = try await task.value
            XCTFail("There is no answer")
        } catch { XCTAssertTrue(error is CancellationError) }
        waiting.withLock { $0 }?.resume(returning: 3)
        await fulfillment(of: [late], timeout: 5)
    }

    func testItGivesUpAtTheLimit() async throws {
        do {
            _ = try await ScreenCall.answer(within: .milliseconds(30)) { await self.neverAnswers() }
            XCTFail("There is no answer")
        } catch { XCTAssertTrue(error is ScreenCall.Unanswered) }
        waiting.withLock { $0 }?.resume(returning: 0)
    }
}
