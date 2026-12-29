import Foundation
import os
import WispHandsCore
import XCTest
@testable import WispHands

/// A page that is opened while the person still talks, and then once more by Claude's step.
final class EarlyPageTests: XCTestCase {
    private final class Browser: AppOpening, @unchecked Sendable {
        let opened = OSAllocatedUnfairLock<[String]>(initialState: [])
        var time: Duration = .milliseconds(50), fails = false

        func open(_ request: OpenRequest, mayComeForward: Bool, through gate: InputGate) async throws -> HandsEffect {
            try await Task.sleep(for: time)
            try gate.check()
            opened.withLock { $0.append("\(request)") }
            if fails { throw HandsFailure.notAnswering }
            return .opened(7)
        }

        func focus(_ name: String, mayComeForward: Bool, through gate: InputGate) async throws -> HandsEffect { .opened(8) }
        func isInFront(_ request: OpenRequest) async -> Bool { false }
        var count: Int { opened.withLock { $0.count } }
    }

    private struct NoPoster: EventPosting { func post(_ event: InputEvent) {} }

    private let browser = Browser(), gate = InputGate(poster: NoPoster()), overleaf = URL(string: "https://overleaf.com")!

    private func early(sinceUse: Duration = .seconds(60)) -> EarlyPage { EarlyPage(browser) { sinceUse } }
    private func step(_ address: String, on early: EarlyPage) async throws -> HandsEffect {
        try await early.open(try OpenRequest.reading(address), mayComeForward: true, through: gate)
    }

    func testTheStepFindsThePageAndOpensNoSecondOne() async throws {
        for address in ["https://overleaf.com", "https://www.overleaf.com/", "overleaf.com"] {
            let early = early(), before = browser.count
            try await early.open(early: overleaf)
            let effect = try await step(address, on: early)
            XCTAssertEqual(effect, .opened(7))
            XCTAssertEqual(browser.count, before + 1, address)
        }
    }

    func testAStepWaitsForAPageThatIsOnItsWay() async throws {
        browser.time = .milliseconds(200)
        let early = early(), overleaf = overleaf
        async let opening: Void = early.open(early: overleaf)
        try await Task.sleep(for: .milliseconds(50))
        let effect = try await step("https://overleaf.com", on: early)
        try await opening
        XCTAssertEqual(effect, .opened(7))
        XCTAssertEqual(browser.count, 1)
    }

    /// Only once: whoever asks for it again a moment later wants another one.
    func testTheSecondStepOpensItAnew() async throws {
        let early = early()
        try await early.open(early: overleaf)
        for _ in 1...2 { _ = try await step("https://overleaf.com", on: early) }
        XCTAssertEqual(browser.count, 2)
    }

    func testAnotherPageOrAUseSinceThenIsOpenedAsEver() async throws {
        let one = early()
        try await one.open(early: overleaf)
        _ = try await step("https://overleaf.com/project", on: one)
        XCTAssertEqual(browser.count, 2)
        let other = early(sinceUse: .zero)
        try await other.open(early: overleaf)
        try await Task.sleep(for: .milliseconds(5))
        _ = try await step("https://overleaf.com", on: other)
        XCTAssertEqual(browser.count, 4)
    }

    func testOneThatDidNotComeIsTriedAgain() async throws {
        let early = early()
        browser.fails = true
        do { try await early.open(early: overleaf); XCTFail("It did not come") } catch { XCTAssertEqual(error as? HandsFailure, .notAnswering) }
        browser.fails = false
        let effect = try await step("https://overleaf.com", on: early)
        XCTAssertEqual(effect, .opened(7))
    }

    /// The hold was no question after all.
    func testNothingIsOpenedOnceItIsTakenBack() async throws {
        let early = early(), overleaf = overleaf
        let opening = Task { try await early.open(early: overleaf) }
        try await Task.sleep(for: .milliseconds(10))
        opening.cancel()
        _ = await opening.result
        XCTAssertEqual(browser.count, 0)
    }
}
