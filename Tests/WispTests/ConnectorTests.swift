import Foundation
import WispCore
import XCTest
@testable import Wisp

/// Which connection answers, what each one is told, and what is left behind.
@MainActor
final class ConnectorTests: PlanTestCase {
    /// A key store in memory that counts how often the key is read. Only used on the main actor.
    private final class Vault: @unchecked Sendable {
        var key: String?
        var reads = 0
        var onRead: (@MainActor () -> Void)?

        init(_ key: String?) { self.key = key }

        var store: KeyStore {
            KeyStore(
                read: {
                    self.reads += 1
                    DispatchQueue.main.sync { MainActor.assumeIsolated { self.onRead?() } }
                    return self.key
                },
                save: { self.key = $0 }, delete: { self.key = nil }
            )
        }
    }

    private static let savedKey = "sk-ant-test"

    /// Settings in the test's own folder instead of the user's preferences.
    private func defaults() throws -> UserDefaults {
        try XCTUnwrap(UserDefaults(suiteName: folder.appending(path: "settings").path))
    }

    private func connector(_ vault: Vault, defaults: UserDefaults, command: String? = nil) async throws -> Connector {
        let connector = Connector(
            setup: try setup(command: command), keyStore: vault.store, client: ClaudeClient(session: StubAPI.session()),
            defaults: defaults
        )
        _ = await connector.loadKey().result
        return connector
    }

    private func signIn(_ isSignedIn: Bool) throws {
        let json = isSignedIn ? #"{"loggedIn": true, "authMethod": "claude.ai"}"# : #"{"loggedIn": false}"#
        try Data(json.utf8).write(to: config.appending(path: "auth.json"))
    }

    private func check(_ connector: Connector) async {
        connector.checkPlan()
        await connector.finishPlanCheck()
    }

    private func ask(_ connector: Connector, _ prompt: String, history: [Exchange] = []) async -> Outcome {
        do {
            let question = ScreenQuestion(prompt: prompt, images: [], history: history, model: .opus)
            return await read(try await connector.ask(question))
        } catch {
            return Outcome(error: error)
        }
    }

    override func setUp() async throws {
        StubAPI.reset()
    }

    // MARK: Choosing

    func testWithoutAChoiceASavedKeyIsUsedAndThePlanOtherwise() {
        for plan in [nil, .ready, .unknown("x"), .signedOut, .missingCLI] as [PlanStatus?] {
            for key in [KeyStatus.missing, .saved, .unreadable("x")] {
                let state = ConnectionState(plan: plan, key: key)
                XCTAssertEqual(state.kind, key == .missing ? .plan : .apiKey)
                XCTAssertEqual(ConnectionState(choice: .plan, plan: plan, key: key).kind, .plan)
                XCTAssertEqual(ConnectionState(choice: .apiKey, plan: plan, key: key).kind, .apiKey)
            }
        }
    }

    func testTheUsersChoiceIsKept() async throws {
        let defaults = try defaults()
        let first = try await connector(Vault(nil), defaults: defaults)
        XCTAssertEqual(first.state.kind, .plan)
        first.choose(.apiKey)
        let later = try await connector(Vault(nil), defaults: defaults)
        XCTAssertEqual(later.state.kind, .apiKey)
    }

    func testSigningInMakesThePlanTheDefaultForGood() async throws {
        let defaults = try defaults()
        try signIn(true)
        let first = try await connector(Vault(nil), defaults: defaults)
        await check(first)
        XCTAssertEqual(first.state.choice, .plan)
        XCTAssertTrue(first.state.isReady)

        try signIn(false)
        let later = try await connector(Vault(Self.savedKey), defaults: defaults)
        await check(later)
        XCTAssertEqual(later.state.kind, .plan, "Signing out must not move the bill to the API account")
        XCTAssertEqual(later.state.missing, .plan(.signedOut))
    }

    func testASavedKeyIsTheDefaultEvenWithAPlan() async throws {
        try signIn(true)
        let vault = Vault(Self.savedKey)
        let connector = try await connector(vault, defaults: try defaults())
        connector.refreshPlan()
        XCTAssertEqual(try launches().count, 0, "Claude Code is not even started")
        await check(connector)
        XCTAssertNil(connector.state.choice, "Being signed in does not choose the plan over a key")
        let outcome = await ask(connector, "hello")
        XCTAssertEqual(outcome.text, "From the API.")
        XCTAssertEqual(connector.state.choice, .apiKey, "The first question settles it")
        XCTAssertEqual(try questions().count, 0)
    }

    func testRemovingTheKeyBringsThePlanBack() async throws {
        try signIn(true)
        let connector = try await connector(Vault(Self.savedKey), defaults: try defaults())
        XCTAssertEqual(connector.state.kind, .apiKey)
        try connector.removeKey()
        await connector.finishPlanCheck()
        XCTAssertEqual(connector.state.choice, .plan)
        XCTAssertTrue(connector.state.isReady)
    }

    func testThePlanIsTriedWhileItIsUnclearWhetherItWorks() async throws {
        try Data("oops".utf8).write(to: config.appending(path: "auth.json"))
        let connector = try await connector(Vault(nil), defaults: try defaults())
        await check(connector)
        XCTAssertEqual(connector.state.kind, .plan)
        XCTAssertNil(connector.state.missing, "The question itself finds out")
        XCTAssertFalse(connector.state.isReady)
        await connector.shutdown()
    }

    // MARK: The bill

    func testNoFailureOfThePlanEverUsesTheKey() async throws {
        try signIn(true)
        let vault = Vault(Self.savedKey)
        let connector = try await connector(vault, defaults: try defaults())
        connector.choose(.plan)
        await check(connector)
        let readsBefore = vault.reads
        for prompt in ["signed-out", "limit", "overloaded", "api-key", "refused", "empty", "other", "crash-always"] {
            let outcome = await ask(connector, prompt)
            // What the app does with every failure. It also takes the state back to signed out here and there.
            _ = connector.failure(from: try XCTUnwrap(outcome.error, prompt))
            XCTAssertEqual(connector.state.kind, .plan, prompt)
        }
        XCTAssertEqual(vault.reads, readsBefore)
        XCTAssertEqual(StubAPI.requests.count, 0)
        await connector.shutdown()
    }

    func testTheKeyConnectionNeverStartsClaudeCode() async throws {
        let connector = try await connector(Vault(Self.savedKey), defaults: try defaults())
        connector.choose(.apiKey)
        connector.refreshPlan()
        connector.warm(model: .opus)
        let outcome = await ask(connector, "hello", history: Self.earlier)
        connector.resetConversation()
        await connector.shutdown()
        XCTAssertEqual(outcome.text, "From the API.")
        XCTAssertEqual(StubAPI.questions.count, 1)
        XCTAssertEqual(StubAPI.questions.first?.value(forHTTPHeaderField: "x-api-key"), Self.savedKey)
        XCTAssertEqual(try launches().count, 0)
    }

    /// The Keychain can show a dialog, and the user can change their mind meanwhile.
    func testAQuestionThatIsStoppedWhileTheKeyIsReadIsNeverSent() async throws {
        let vault = Vault(Self.savedKey)
        let connector = try await connector(vault, defaults: try defaults())
        connector.choose(.apiKey)
        var asking: Task<Outcome, Never>?
        vault.onRead = { asking?.cancel() }
        let task = Task { await self.ask(connector, "hello") }
        asking = task
        let outcome = await task.value
        XCTAssertTrue(outcome.error is CancellationError)
        try await Task.sleep(for: .milliseconds(100))
        XCTAssertEqual(StubAPI.questions.count, 0)
    }

    func testHoldingTheKeysOpensTheConnectionWithoutTheKeyOrAnyContent() async throws {
        let vault = Vault(Self.savedKey)
        let connector = try await connector(vault, defaults: try defaults())
        connector.choose(.apiKey)
        let readsBefore = vault.reads
        connector.warm(model: .sonnet)
        try await eventually("the connection was opened") { StubAPI.requests.count == 1 }
        let request = try XCTUnwrap(StubAPI.requests.first)
        XCTAssertEqual(request.httpMethod, "HEAD")
        XCTAssertEqual(request.url?.absoluteString, "https://api.anthropic.com/")
        XCTAssertNil(request.value(forHTTPHeaderField: "x-api-key"))
        XCTAssertNil(request.httpBody ?? request.httpBodyStream.map { _ in Data() })
        XCTAssertEqual(vault.reads, readsBefore)
    }

    func testOpeningTheConnectionNeverFollowsARedirect() async throws {
        StubAPI.redirect = URL(string: "https://example.com/")
        ClaudeClient(session: StubAPI.session()).openConnection()
        try await eventually("the redirect came back") { StubAPI.requests.count == 1 }
        try await Task.sleep(for: .milliseconds(100))
        XCTAssertEqual(StubAPI.requests.map { $0.url?.host() }, ["api.anthropic.com"])
    }

    func testHoldingTheKeysWithThePlanOnContactsNothing() async throws {
        let connector = try await connector(Vault(Self.savedKey), defaults: try defaults())
        connector.choose(.plan)
        connector.warm(model: .sonnet)
        await connector.shutdown()
        XCTAssertEqual(StubAPI.requests.count, 0)
    }

    func testAMissingKeyIsReportedOnlyWhileTheKeyIsOn() async throws {
        try signIn(true)
        let connector = try await connector(Vault(nil), defaults: try defaults())
        await check(connector)
        XCTAssertNil(connector.state.missing)
        connector.choose(.apiKey)
        XCTAssertEqual(connector.state.missing, .missingKey)
        let outcome = await ask(connector, "hello")
        XCTAssertEqual(outcome.error as? ClaudeError, .missingKey)
        await connector.shutdown()
    }

    // MARK: Failures

    func testLosingTheSignInShowsInTheStateAndInTheSharedError() async throws {
        try signIn(true)
        let connector = try await connector(Vault(nil), defaults: try defaults())
        for (prompt, expected) in [("signed-out", PlanError.signedOut), ("api-key", .billsAPIKey)] {
            await check(connector)
            XCTAssertTrue(connector.state.isReady)
            let outcome = await ask(connector, prompt)
            let failure = connector.failure(from: try XCTUnwrap(outcome.error))
            XCTAssertEqual(failure as? ClaudeError, .plan(expected))
            XCTAssertEqual(connector.state.missing, .plan(.signedOut))
        }
        await connector.shutdown()
    }

    func testAMissingCommandIsNoticed() async throws {
        let connector = try await connector(Vault(nil), defaults: try defaults(), command: "/nowhere/else")
        await check(connector)
        XCTAssertEqual(connector.state.missing, .plan(.missingCLI))
    }

    // MARK: Warming, forgetting, stopping

    func testAWarmProcessAnswersTheQuestion() async throws {
        let connector = try await connector(Vault(nil), defaults: try defaults())
        connector.choose(.plan)
        connector.warm(model: .opus)
        let outcome = await ask(connector, "hello")
        XCTAssertEqual(outcome.text, "Hello there.")
        let conversations = try launches().filter { ($0.entry["args"] as? [String])?.first == "-p" }
        XCTAssertEqual(conversations.count, 1)
        await connector.shutdown()
    }

    func testForgettingNeverHitsAQuestionAskedRightAfterIt() async throws {
        let connector = try await connector(Vault(nil), defaults: try defaults())
        connector.choose(.plan)
        for round in 1...10 {
            _ = await ask(connector, "hello")
            connector.resetConversation()
            let next = await ask(connector, "hello")
            XCTAssertEqual(next.text, "Hello there.", "round \(round)")
            XCTAssertNil(next.error, "round \(round)")
        }
        XCTAssertEqual(try questions().map(\.count), Array(repeating: 1, count: 20), "Nothing of the old conversation is sent")
        await connector.shutdown()
    }

    /// The app cancels the task of the old question and starts a new one at once, wherever the old one happens to be.
    func testACancelledQuestionNeverReachesTheNextAnswer() async throws {
        let connector = try await connector(Vault(nil), defaults: try defaults())
        connector.choose(.plan)
        for round in 0..<30 {
            let old = Task { await self.ask(connector, "slow") }
            if round % 3 > 0 { try await Task.sleep(for: .milliseconds(round * 3)) }
            old.cancel()
            let next = await ask(connector, "hello")
            XCTAssertEqual(next.text, "Hello there.", "round \(round)")
            XCTAssertNil(next.error, "round \(round)")
            _ = await old.value
        }
        await connector.shutdown()
    }

    func testSwitchingStopsThePlanAndSwitchingBackBringsTheConversation() async throws {
        let connector = try await connector(Vault(Self.savedKey), defaults: try defaults())
        connector.choose(.plan)
        _ = await ask(connector, "hello")
        connector.choose(.apiKey)
        let viaKey = await ask(connector, "hello", history: Self.earlier)
        XCTAssertEqual(viaKey.text, "From the API.")
        XCTAssertEqual(try launches().filter { isAlive($0.pid) }.count, 0)
        connector.choose(.plan)
        _ = await ask(connector, "hello", history: Self.earlier)
        XCTAssertEqual(try questions().map(\.count), [1, 2])
        await connector.shutdown()
    }

    func testTheAppPassesForgettingSwitchingAndQuittingOn() async throws {
        let connector = try await connector(Vault(nil), defaults: try defaults())
        let app = AppState(connector: connector)
        app.use(.plan)
        _ = await ask(connector, "hello")
        app.clearHistory()
        _ = await ask(connector, "hello")
        XCTAssertEqual(try questions().map(\.count), [1, 1])
        XCTAssertEqual(try launches().filter { ($0.entry["args"] as? [String])?.first == "-p" }.count, 2)

        await app.shutdown()
        XCTAssertEqual(try launches().filter { isAlive($0.pid) }.count, 0)
        app.use(.apiKey)
        XCTAssertEqual(app.connection.kind, .apiKey)
        XCTAssertFalse(app.canAsk, "There is no key")
        await app.shutdown()
    }

    func testQuittingEndsARunningSignInCheck() async throws {
        try setMode("hang")
        let connector = try await connector(Vault(nil), defaults: try defaults())
        connector.checkPlan()
        try await eventually("the check started") { try launches().count == 1 }
        await connector.shutdown()
        XCTAssertEqual(try launches().filter { isAlive($0.pid) }.count, 0)
        XCTAssertNil(connector.state.plan, "It did not find out anything")
        XCTAssertFalse(connector.state.isCheckingPlan)
    }

    func testAfterItWasStoppedTheConnectionCanBeUsedAndCheckedAgain() async throws {
        try signIn(true)
        let connector = try await connector(Vault(nil), defaults: try defaults())
        await connector.shutdown()
        await check(connector)
        XCTAssertTrue(connector.state.isReady)
        let outcome = await ask(connector, "hello")
        XCTAssertEqual(outcome.text, "Hello there.")
        await connector.shutdown()
    }

    func testQuittingLeavesNoProcessBehind() async throws {
        try setMode("keep-running")
        let connector = try await connector(Vault(nil), defaults: try defaults())
        connector.choose(.plan)
        let hung = Task { await self.ask(connector, "hard-hang") }
        try await eventually("the question arrived") { try questions().count == 1 }
        hung.cancel()
        await connector.shutdown()
        XCTAssertEqual(try launches().filter { isAlive($0.pid) }.count, 0)
        _ = await hung.value
    }
}
