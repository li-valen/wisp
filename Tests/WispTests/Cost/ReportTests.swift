import WispCore
import WispHandsCore
import XCTest
@testable import Wisp

/// "Copy a report" says how Wisp is and never what it was used for.
@MainActor
final class ReportTests: CostTestCase {
    private static let secret = "PAYROLL-7781"

    private func assertSecretStays(_ app: AppState, _ place: String, line: UInt = #line) {
        let text = app.report().text
        XCTAssertFalse(text.localizedCaseInsensitiveContains("payroll"), "\(place):\n\(text)", line: line)
        XCTAssertFalse(text.contains("7781"), place, line: line)
    }

    // MARK: What is in it

    func testItSaysHowWispIs() async throws {
        let app = try app(CountedAPI.session(.init()))
        await app.connector.finishKeyCheck()
        let empty = app.report().text
        for line in ["Microphone", "Screen Recording", "Accessibility", "Shortcut", "Control and Option", "API key", "saved", "claude-sonnet-5-6", "Head start", "macOS"] {
            XCTAssertTrue(empty.contains(line), "\(line) in\n\(empty)")
        }
        XCTAssertTrue(empty.contains("Nothing was asked since Wisp was opened."))
        XCTAssertTrue(empty.contains("No problem since Wisp was opened."))
        XCTAssertFalse(empty.contains("sk-ant"))
        await app.shutdown()
    }

    func testItHasTheTimeOfEachStepOfASpokenQuestion() async throws {
        let app = try app(CountedAPI.session(.init()))
        app.beginListening()
        try await Task.sleep(for: .milliseconds(600))
        app.finishListening()
        try await finish(app)
        let text = app.report().text
        let steps = ["Words understood", "Pictures ready", "Question sent", "Claude's first word", "First sentence", "First sound"]
        for step in steps { XCTAssertNotNil(text.firstMatch(of: try Regex("\(step) +\\d+\\.\\d\\d s")), "\(step) in\n\(text)") }
        let places = steps.compactMap { text.range(of: $0)?.lowerBound }
        XCTAssertEqual(places, places.sorted())
        XCTAssertTrue(text.contains("Look 1  "), text)
        XCTAssertTrue(text.contains("read 6,000, 5,000 of it kept from before, wrote 200\n"), text)
        XCTAssertTrue(text.contains("after letting go of the keys"))
        await app.shutdown()
    }

    func testATypedQuestionCountsFromReturn() async throws {
        let app = try app(CountedAPI.session(.init()))
        try await ask(app)
        let text = app.report().text
        XCTAssertTrue(text.contains("after Return or a click"))
        XCTAssertTrue(text.contains("Pictures ready"))
        XCTAssertFalse(text.contains("Words understood"))
        await app.shutdown()
    }

    func testTheLastProblemHasItsNameAndItsTime() async throws {
        let app = try app(CountedAPI.session(.init(failure: .notConnectedToInternet)))
        _ = try await fail(app)
        XCTAssertNotNil(app.report().text.firstMatch(of: #/Last problem: the answer did not come through: This Mac is offline, [A-Z]/#))
        await app.shutdown()
    }

    func testItSaysWhoWasTooBusy() async throws {
        let busy = CountedAPI.Reply(status: 529)
        let answered = try app(CountedAPI.session(busy, busy, .init()))
        try await ask(answered)
        XCTAssertTrue(answered.report().text.contains("Answered by claude-haiku-5-5, because claude-sonnet-5-6 was too busy:"), answered.report().text)
        await answered.shutdown()

        let failed = try app(CountedAPI.session(busy))
        _ = try await fail(failed)
        let text = failed.report().text
        XCTAssertTrue(text.contains("Asked claude-haiku-5-5, because claude-sonnet-5-6 was too busy:"), text)
        XCTAssertFalse(text.contains("Answered by"), text)
        await failed.shutdown()
    }

    func testHowATaskEndedIsALineOfItsOwn() async throws {
        let done = CostTestCase.steps("@do done \"Sent it.\"\n")
        let app = try app(CountedAPI.session(.init(text: CostTestCase.steps("Sure.\n@do click e1\n")), .init(text: done)))
        try await ask(app, "Click Send")
        XCTAssertNotNil(app.report().text.firstMatch(of: #/Answered by claude-sonnet-5-6:\nLook 1 .*\nLook 2 .*\nEnded +done\n/#), app.report().text)
        await app.shutdown()
    }

    func testAKeychainThatRefusesHasItsNumber() async throws {
        let locked = KeychainError.status(-25_308)
        let app = try app(CountedAPI.session(.init()), vault: Vault("x", refusal: locked, deletion: locked))
        app.loadKey()
        try await eventually("it says so") { app.phase == .failed(locked.localizedDescription) }
        XCTAssertEqual(app.record.trouble?.name, "the Keychain refused (-25308)")
        app.fail("Something else")
        app.removeKey()
        XCTAssertEqual(app.phase, .failed(locked.localizedDescription))
        XCTAssertEqual(app.record.trouble?.name, "the Keychain refused (-25308)")
        await app.shutdown()
    }

    /// The panel then says it beside the key.
    func testWithThePlanAKeyThatCannotBeReadIsNoProblem() async throws {
        let app = try app(CountedAPI.session(.init()), vault: Vault("x", refusal: .unreadable), via: .plan)
        app.loadKey()
        await app.connector.finishKeyCheck()
        XCTAssertEqual(app.phase, .idle)
        XCTAssertNil(app.record.trouble)
        await app.shutdown()
    }

    // MARK: What never is

    func testNothingOfAQuestionIsInIt() async throws {
        let secret = Self.secret
        let hands = NotedHands()
        hands.fails = { _ in .system(secret) }
        let answer = "@board flow \"\(secret)\"\n@node a \"\(secret)\" start\n\(secret) is up here.\n" + CostTestCase.steps("@do type \"\(secret)\"\n")
        let app = try app(CountedAPI.session(.init(text: answer), .init(text: answer), .init(text: CostTestCase.steps("@do done \"\(secret)\"\n"))), hands: hands)
        app.typed.text = secret
        try await ask(app, "What is \(secret)?")
        XCTAssertTrue(app.lastReply.contains(secret))
        assertSecretStays(app, "a task with a board")
        app.notice = secret
        app.hands.log.asked(RiskQuestion(risk: .send, app: secret, name: secret, window: secret))
        assertSecretStays(app, "the notice and the question before a step")
        for end in [HandsOutcome.done(secret), .answered, .stopped(.escape), .gaveUp(.failures)] {
            app.record.ended(end)
            assertSecretStays(app, "\(end)")
        }
        await app.shutdown()
    }

    func testNoMessageFromElsewhereIsInIt() async throws {
        let secret = Self.secret
        struct Strange: LocalizedError { let errorDescription: String?; let detail: String }
        enum Quoting: Error { case plain, quoting(String), named(file: String) }
        let errors: [any Error] = [
            ClaudeError.http(400, secret), ClaudeError.stream(secret), ClaudeError.stream("Claude could not be reached (network error \(secret))."),
            ClaudeError.plan(.other(secret)), PlanError.other(secret), DictationError.audio(secret), DictationError.recognition(secret),
            ScreenCaptureError.captureFailed(secret), KeychainError.otherSecret(expectedPrefix: secret), HandsFailure.noSuchApp,
            HandsFailure.system(secret), Strange(errorDescription: secret, detail: secret), Quoting.quoting(secret), Quoting.named(file: secret),
            NSError(domain: NSCocoaErrorDomain, code: 4, userInfo: [NSLocalizedDescriptionKey: secret, NSFilePathErrorKey: secret]),
        ]
        let app = try app(CountedAPI.session(.init()))
        for error in errors {
            app.fail(Problem(error.localizedDescription, cause: error))
            assertSecretStays(app, "\(type(of: error))")
            XCTAssertFalse(app.record.trouble?.name.isEmpty ?? true)
        }
        app.fail(secret)
        assertSecretStays(app, "a message without a cause")
        XCTAssertTrue(Trouble.name(of: Quoting.plain).hasSuffix("(plain)"))
        XCTAssertTrue(Trouble.name(of: Quoting.quoting(secret)).hasSuffix("(quoting)"))
        await app.shutdown()
    }

    func testTheKeyAndWhatTheKeychainSaysStayOut() async throws {
        let unreadable = try app(CountedAPI.session(.init()), vault: Vault(Self.secret, refusal: .otherSecret(expectedPrefix: Self.secret)))
        await unreadable.connector.finishKeyCheck()
        guard case .unreadable = unreadable.connection.key else { return XCTFail("\(unreadable.connection.key)") }
        assertSecretStays(unreadable, "the Keychain")
        await unreadable.shutdown()
        let saved = try app(CountedAPI.session(.init()), vault: Vault("sk-ant-" + Self.secret))
        try await ask(saved)
        assertSecretStays(saved, "the key")
        await saved.shutdown()
    }

    /// What the client says by itself about a connection is worth having, and it has to be known by its exact words.
    func testOwnWordsAboutTheConnectionAreCopied() async throws {
        for (code, words) in [
            (URLError.notConnectedToInternet, "This Mac is offline"), (.networkConnectionLost, "The connection was lost"),
            (.timedOut, "Claude took too long to answer"), (.badServerResponse, "Claude could not be reached (network error -1011)"),
        ] {
            let request = try ClaudeRequestBuilder.urlRequest(apiKey: "k", model: .haiku, system: "S", history: [], images: [], prompt: "p")
            let outcome = await read(ClaudeClient(session: CountedAPI.session(.init(failure: code))).stream(request, retries: false))
            XCTAssertEqual(Trouble.name(of: try XCTUnwrap(outcome.error)), "the answer did not come through: \(words)")
        }
    }

    // MARK: The button

    func testItIsCopiedAsAWhole() async throws {
        let app = try app(CountedAPI.session(.init()))
        XCTAssertTrue(app.copyReport())
        XCTAssertEqual(copied.count, 1)
        XCTAssertTrue(copied[0].hasPrefix("Wisp report, "))
        canCopy = false
        XCTAssertFalse(app.copyReport())
        await app.shutdown()
    }
}

/// When a step was reached, and that a later answer does not change it.
final class StepTimesTests: XCTestCase {
    func testOnlyTheFirstTimeCounts() {
        let start = ContinuousClock.now
        let times = StepTimes(isSpoken: true, at: start)
            .reaching(.pictures, at: start + .milliseconds(120)).reaching(.firstSpeech, at: start + .seconds(1)).reaching(.firstSpeech, at: start + .seconds(9))
        XCTAssertEqual(times.reached, [.pictures: .milliseconds(120), .firstSpeech: .seconds(1)])
    }
}
