import WispCore
import XCTest
@testable import Wisp

/// Claude is too busy, and Fast answers instead.
@MainActor
final class StandInTests: CostTestCase {
    private static let busy = CountedAPI.Reply(status: 529)
    private static let note = "Balanced is too busy, so this is Fast."

    func testAfterTwoTriesFastAnswersAndSaysSo() async throws {
        let app = try app(CountedAPI.session(Self.busy, Self.busy, .init(text: "It is up here.")))
        let start = ContinuousClock.now
        try await ask(app)
        XCTAssertEqual(CountedAPI.models, ["sonnet", "sonnet", "haiku"])
        XCTAssertEqual(app.lastReply, "It is up here.")
        XCTAssertEqual(heard.all, [Self.note, "It is up here."])
        XCTAssertEqual(app.notice, Self.note, "for whoever has the sound off")
        XCTAssertEqual(app.model, .sonnet, "the choice stays")
        XCTAssertEqual(app.record.cost?.words(in: Locale(identifier: "en_US")), "Fast answered. 1 look, 6,200 tokens")
        let asked = try XCTUnwrap(app.record.looks.first?.askedAt)
        XCTAssertLessThan(start.duration(to: asked), .milliseconds(1_500), "only one short wait")
        await app.shutdown()
    }

    func testTheNoteIsNoPartOfTheConversation() async throws {
        let app = try app(CountedAPI.session(Self.busy, Self.busy, .init(text: "It is up here.")))
        try await ask(app)
        XCTAssertEqual(app.conversation.exchanges, [Exchange(user: "Where is Save?", assistant: "It is up here.")])
        await app.shutdown()
    }

    func testTheNextQuestionGoesToTheChosenModelAgain() async throws {
        let app = try app(CountedAPI.session(Self.busy, Self.busy, .init()))
        try await ask(app)
        try await ask(app, "And Open?")
        XCTAssertEqual(CountedAPI.models, ["sonnet", "sonnet", "haiku", "sonnet"])
        XCTAssertNil(app.record.cost?.standIn)
        await app.shutdown()
    }

    /// The API can also say so in the stream.
    func testAnOverloadBeforeTheFirstWordCounts() async throws {
        let cut = CountedAPI.Reply(text: "", breaksWith: "overloaded_error")
        let app = try app(CountedAPI.session(cut, cut, .init()))
        try await ask(app)
        XCTAssertEqual(CountedAPI.models, ["sonnet", "sonnet", "haiku"])
        await app.shutdown()
    }

    func testAfterTheFirstWordNobodyStepsIn() async throws {
        let app = try app(CountedAPI.session(.init(text: "It is up here. Then ", breaksWith: "overloaded_error"), .init()))
        let reason = try await fail(app)
        XCTAssertEqual(reason, ClaudeError.overloaded.localizedDescription)
        XCTAssertEqual(CountedAPI.models, ["sonnet"])
        await app.shutdown()
    }

    /// The person stops Wisp just when Fast was asked and the main thread is busy.
    func testStoppedWhileFastStepsInItStaysStopped() async throws {
        for _ in 0 ..< 3 {
            let vault = Vault("sk-ant-test")
            let app = try app(CountedAPI.session(.init(status: 529, headers: ["retry-after": "9"]), .init()), vault: vault)
            try await eventually("the key is known") { app.connection.key == .saved }
            vault.onRead { [weak app] count in
                guard count == 2 else { return }
                DispatchQueue.main.async {
                    usleep(30_000)
                    MainActor.assumeIsolated { app?.cancel() }
                }
            }
            app.ask("Where is Save?")
            try await eventually("Fast was asked") { vault.reads == 2 }
            try await Task.sleep(for: .milliseconds(300))
            XCTAssertEqual(app.phase, .idle)
            XCTAssertNil(app.notice)
            XCTAssertEqual(heard.all, [])
            await app.shutdown()
        }
    }

    /// The panel says that Deep reads proofs more carefully, also when it was not the person who chose Fast.
    func testAProofThatFastCheckedInsteadIsMentioned() async throws {
        let app = try app(CountedAPI.session(Self.busy, Self.busy, .init(text: "Zero is left out."), .init()))
        try await ask(app, "Check my proof")
        XCTAssertTrue(app.proofs.hasCheckedWithFast)
        XCTAssertEqual(app.proofs.tip(whileOn: app.model), "Fast checked this one. Deep is more careful.")
        try await ask(app, "Check my proof")
        XCTAssertEqual(CountedAPI.models.last, "sonnet")
        XCTAssertFalse(app.proofs.hasCheckedWithFast, "the next check is by the chosen model again")
        await app.shutdown()
    }

    func testTheTipIsAsBeforeForWhoeverChoseFast() async throws {
        let app = try app(CountedAPI.session(.init(text: "Zero is left out.")))
        app.model = .haiku
        try await ask(app, "Check my proof")
        XCTAssertEqual(app.proofs.tip(whileOn: .haiku), "Deep reads proofs more carefully.")
        XCTAssertNil(app.proofs.tip(whileOn: .opus), "it was taken to heart")
        await app.shutdown()
    }

    // MARK: All looks stay with one model

    func testATaskThatFastBeganIsFastsToTheEnd() async throws {
        let click = CostTestCase.steps("Sure.\n@do click e1\n"), done = CostTestCase.steps("@do done \"Sent it.\"\n")
        let app = try app(CountedAPI.session(Self.busy, Self.busy, .init(text: click), .init(text: done)))
        try await ask(app, "Click Send")
        XCTAssertEqual(CountedAPI.models, ["sonnet", "sonnet", "haiku", "haiku"])
        XCTAssertEqual(app.record.cost?.looks.count, 2)
        XCTAssertEqual(app.record.cost?.standIn, .haiku)
        await app.shutdown()
    }

    func testALaterLookNeverChangesTheModel() async throws {
        let click = CostTestCase.steps("Sure.\n@do click e1\n")
        let app = try app(CountedAPI.session(.init(text: click), Self.busy))
        let reason = try await fail(app, "Click Send")
        XCTAssertEqual(reason, ClaudeError.overloaded.localizedDescription + " It was already sent.")
        XCTAssertEqual(CountedAPI.models, ["sonnet", "sonnet", "sonnet", "sonnet"], "tried again twice, as ever")
        await app.shutdown()
    }

    // MARK: When nobody can step in

    func testOnceOnly() async throws {
        let app = try app(CountedAPI.session(Self.busy))
        let reason = try await fail(app)
        XCTAssertEqual(reason, ClaudeError.overloaded.localizedDescription)
        XCTAssertEqual(CountedAPI.models, ["sonnet", "sonnet", "haiku", "haiku", "haiku"])
        XCTAssertEqual(app.record.trouble?.name, "Claude was overloaded")
        await app.shutdown()
    }

    func testFastHasNobody() async throws {
        let app = try app(CountedAPI.session(Self.busy))
        app.model = .haiku
        _ = try await fail(app)
        XCTAssertEqual(CountedAPI.models, ["haiku", "haiku", "haiku"])
        XCTAssertEqual(heard.all, [])
        await app.shutdown()
    }

    func testOtherFailuresAreNoReason() async throws {
        for reply in [CountedAPI.Reply(status: 429), .init(status: 500), .init(status: 401)] {
            let app = try app(CountedAPI.session(reply))
            _ = try await fail(app)
            XCTAssertEqual(Set(CountedAPI.models), ["sonnet"], "\(reply.status)")
            await app.shutdown()
        }
    }

    /// It would go to a process that knows the conversation with another model, and counts toward the same limits.
    func testNeverWithThePlan() async throws {
        let app = try app(CountedAPI.session(.init()), via: .plan)
        let reply = ArrivingReply(AsyncThrowingStream { $0.finish() })
        reply.question = ScreenQuestion(prompt: "p", images: [], history: [], model: .sonnet)
        let isStandingIn = try await app.standsIn(for: reply)
        XCTAssertFalse(isStandingIn)
        XCTAssertEqual(CountedAPI.asked, [])
        await app.shutdown()
    }
}

/// An early question is not tried again by itself, and the real one that follows it gets its two tries.
@MainActor
final class EarlyStandInTests: EarlyTestCase {
    func testFastStepsInAfterAnEarlyQuestionToo() async throws {
        let app = try app(session: CountedAPI.session(.init(status: 529), .init(status: 529), .init(status: 529), .init()))
        try await hold(app)
        XCTAssertEqual(CountedAPI.models, ["sonnet", "sonnet", "sonnet", "haiku"])
        XCTAssertEqual(app.record.cost?.standIn, .haiku)
        XCTAssertEqual(app.record.cost?.tokens.total, 6_200)
        await app.shutdown()
    }
}
