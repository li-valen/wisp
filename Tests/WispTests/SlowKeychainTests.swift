import Combine
import Foundation
import WispCore
import XCTest
@testable import Wisp

/// The Keychain can show a dialog, and answers only when that is over. Nothing of Wisp may stand still meanwhile.
@MainActor
final class SlowKeychainTests: CostTestCase {
    /// Answers when a test says so.
    final class Dialog: @unchecked Sendable {
        private let lock = NSCondition()
        private var key: String?, isOpen = true, waiting = 0, wasOnMain = false, count = 0
        /// How many reads wait now.
        var waits: Int { lock.withLock { waiting } }
        var reads: Int { lock.withLock { count } }
        var hasHeldUpTheMainThread: Bool { lock.withLock { wasOnMain } }

        init(_ key: String?) { self.key = key }

        func close() {
            lock.withLock { isOpen = false }
            lock.broadcast()
        }

        private func read() -> String? {
            lock.lock()
            defer { lock.unlock() }
            count += 1
            let found = key  // as it was when it was asked
            if Thread.isMainThread { wasOnMain = true; return found }  // or the test would hang
            waiting += 1
            while isOpen { lock.wait() }
            waiting -= 1
            return found
        }

        var store: KeyStore {
            KeyStore(read: { self.read() }, save: { key in self.lock.withLock { self.key = key } }, delete: { self.lock.withLock { self.key = nil } })
        }
    }

    private func connector(_ dialog: Dialog, _ choice: ConnectionKind? = nil) throws -> Connector {
        let defaults = try settings()
        if let choice { defaults.set(choice.rawValue, forKey: "connection") }
        return Connector(setup: try setup(), keyStore: dialog.store, client: ClaudeClient(session: CountedAPI.session(.init())), defaults: defaults)
    }

    func testLaunchDoesNotWaitAndStopWorks() async throws {
        let dialog = Dialog("sk-ant-test")
        let app = AppState(connector: try connector(dialog, .apiKey), senses: try senses(), defaults: try settings())
        app.loadKey()
        XCTAssertEqual(app.connection.key, .reading)
        try await eventually("the Keychain is asked") { dialog.waits == 1 }
        XCTAssertFalse(dialog.hasHeldUpTheMainThread)
        XCTAssertNil(app.connection.missing, "nobody is sent to type a key that may be there")

        app.ask("Where is Save?")
        try await Task.sleep(for: .milliseconds(300))
        XCTAssertEqual(app.phase, .thinking)
        XCTAssertEqual(dialog.reads, 1, "one dialog, and not two")
        app.cancel()
        XCTAssertEqual(app.phase, .idle)
        dialog.close()
        await app.connector.finishKeyCheck()
        try await Task.sleep(for: .milliseconds(100))
        XCTAssertEqual(CountedAPI.questions, [], "it was stopped")
        XCTAssertEqual(app.connection.key, .saved)
        try await ask(app)
        XCTAssertEqual(CountedAPI.questions.count, 1)
        await app.shutdown()
    }

    /// Without a choice a saved key counts more than the plan, also when it takes longer.
    func testAQuestionBeforeTheKeyIsKnownFindsTheRightConnection() async throws {
        let dialog = Dialog("sk-ant-test")
        let connector = try connector(dialog)
        try Data(#"{"loggedIn": true, "authMethod": "claude.ai"}"#.utf8).write(to: config.appending(path: "auth.json"))
        connector.loadKey()
        connector.refreshPlan()
        connector.checkPlan()
        await connector.finishPlanCheck()
        XCTAssertNil(connector.state.choice, "nothing is settled before the key is known")
        let asking = Task { try await connector.ask(ScreenQuestion(prompt: "hello", images: [], history: [], model: .opus)) }
        try await eventually("the Keychain is asked") { dialog.waits == 1 }
        XCTAssertNil(connector.state.choice)
        dialog.close()
        for try await _ in try await asking.value {}
        XCTAssertEqual(connector.state.choice, .apiKey)
        XCTAssertEqual(CountedAPI.questions.count, 1)
        await connector.shutdown()
    }

    func testAPlanThatIsReadyIsStillTheDefaultWithoutAKey() async throws {
        let dialog = Dialog(nil)
        let connector = try connector(dialog)
        try Data(#"{"loggedIn": true, "authMethod": "claude.ai"}"#.utf8).write(to: config.appending(path: "auth.json"))
        connector.loadKey()
        connector.refreshPlan()
        XCTAssertFalse(connector.state.isCheckingPlan, "it waits for the key")
        dialog.close()
        await connector.finishKeyCheck()
        await connector.finishPlanCheck()
        XCTAssertEqual(connector.state.choice, .plan)
        await connector.shutdown()
    }

    func testThePlanChosenMeanwhileIsChecked() async throws {
        let dialog = Dialog(nil)
        let connector = try connector(dialog)
        connector.loadKey()
        connector.choose(.plan)
        XCTAssertTrue(connector.state.isCheckingPlan)
        dialog.close()
        await connector.shutdown()
    }

    func testAnOldReadChangesNothingAfterASaveOrARemoval() async throws {
        let (removed, saved) = (Dialog("old"), Dialog(nil))
        let (one, other) = (SavedKey(store: removed.store) { $0 }, SavedKey(store: saved.store) { $0 })
        let (first, second) = (one.startReading(), other.startReading())
        try await eventually("both are asked") { removed.waits == 1 && saved.waits == 1 }
        try one.remove()
        try other.save("new")
        XCTAssertEqual([one.status, other.status], [.missing, .saved])
        var seen: [KeyStatus] = []
        let watch = one.$status.dropFirst().sink { seen += [$0] }
        removed.close()
        saved.close()
        let (gone, found) = (await first.result, await second.result)
        XCTAssertThrowsError(try gone.get()) { XCTAssertEqual($0 as? ClaudeError, .missingKey) }
        XCTAssertEqual(try found.get(), "new", "whoever waits gets the key of now")
        XCTAssertEqual([one.status, other.status], [.missing, .saved])
        XCTAssertFalse(seen.contains(.saved), "not even for a moment")
        watch.cancel()
    }

    func testTheKeyOfAnotherModelGoesTheSameWay() async throws {
        let dialog = Dialog("k")
        let desk = OtherDesk(defaults: try settings(), keys: { _ in dialog.store }, client: OtherClient(session: ChatAPI.talk(.says("Hi."))))
        desk.open()
        XCTAssertEqual(desk.state.key, .reading)
        try await eventually("the Keychain is asked") { dialog.waits == 1 }
        XCTAssertFalse(dialog.hasHeldUpTheMainThread)
        XCTAssertEqual(ChatAPI.asked, [], "nothing goes out before the key is there")
        desk.choose(.openRouter)
        desk.choose(.ollama)
        dialog.close()
        await desk.settle()
        XCTAssertEqual(desk.state.key, .missing, "it belonged to somebody else")
        XCTAssertTrue(ChatAPI.asked.allSatisfy { $0.key == nil })
    }

    private func senses() throws -> Senses {
        Senses(
            permissions: Permissions(defaults: try settings(), reader: .allGranted), dictation: Dictation(ears: ScriptedEars(SpokenScript())),
            speaker: Speaker(makeSynthesizer: { SilentSynthesizer() }),
            camera: Camera(find: { TwoDisplays.shots() }, displayFrames: { TwoDisplays.all.map(\.frame) }, pointer: { .zero }),
            drawings: Drawings(displays: { TwoDisplays.all }, pointer: { .zero })
        )
    }
}
