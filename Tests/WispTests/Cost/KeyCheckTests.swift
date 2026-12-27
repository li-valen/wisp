import SwiftUI
import WispCore
import XCTest
@testable import Wisp

/// A wrong key is noticed when it is saved.
@MainActor
final class KeyCheckTests: CostTestCase {
    nonisolated private static let key = "sk-ant-new"

    private func save(_ key: String = KeyCheckTests.key, answer reply: CountedAPI.Reply) async throws -> (app: AppState, vault: Vault, isSaved: Bool) {
        let vault = Vault(nil)
        let app = try app(CountedAPI.session(reply), vault: vault)
        let isSaved = await app.checkAndSaveKey(key)
        return (app, vault, isSaved)
    }

    func testAnthropicIsAskedOnceAndNobodyElse() async throws {
        let (app, vault, isSaved) = try await save(" sk-ant-new\n", answer: .init())
        XCTAssertTrue(isSaved)
        XCTAssertEqual(vault.key, Self.key)
        XCTAssertEqual(CountedAPI.asked, [.init(method: "GET", address: "https://api.anthropic.com/v1/models?limit=1", key: Self.key, model: nil)])
        XCTAssertEqual(app.connection.key, .saved)
        XCTAssertNil(app.notice)
        await app.shutdown()
    }

    func testARefusedKeyIsNotSaved() async throws {
        for status in [401, 403] {
            let (app, vault, isSaved) = try await save(answer: .init(status: status))
            XCTAssertFalse(isSaved)
            XCTAssertNil(vault.key)
            XCTAssertEqual(app.phase, .failed(KeyRefused().localizedDescription))
            XCTAssertEqual(app.record.trouble?.name, "Anthropic did not accept the API key")
            await app.shutdown()
        }
    }

    /// Whatever says nothing about the key must not keep anybody from saving it.
    func testWithoutAnAnswerItIsSavedAllTheSame() async throws {
        let replies: [CountedAPI.Reply] = [
            .init(failure: .notConnectedToInternet), .init(failure: .timedOut), .init(status: 500), .init(status: 529), .init(status: 404),
        ]
        for reply in replies {
            let (app, vault, isSaved) = try await save(answer: reply)
            XCTAssertTrue(isSaved)
            XCTAssertEqual(vault.key, Self.key)
            XCTAssertEqual(app.notice, AppState.savedUnchecked)
            XCTAssertEqual(app.phase, .idle)
            await app.shutdown()
        }
    }

    /// Nothing is claimed about the credit: that shows with the first question.
    func testAKeyWithoutCreditIsAGoodKey() async throws {
        for status in [402, 429] {
            let (app, vault, isSaved) = try await save(answer: .init(status: status))
            XCTAssertTrue(isSaved)
            XCTAssertEqual(vault.key, Self.key)
            XCTAssertNil(app.notice)
            await app.shutdown()
        }
    }

    func testAnotherSecretNeverLeavesTheMac() async throws {
        let (app, vault, isSaved) = try await save("ghp_somethingelse", answer: .init())
        XCTAssertFalse(isSaved)
        XCTAssertNil(vault.key)
        XCTAssertEqual(CountedAPI.asked, [])
        await app.shutdown()
    }

    func testARedirectDoesNotGetTheKey() async throws {
        let (app, vault, _) = try await save(answer: .init(status: 302, headers: ["Location": "https://example.com/"]))
        try await Task.sleep(for: .milliseconds(100))
        XCTAssertEqual(CountedAPI.asked.map(\.address), ["https://api.anthropic.com/v1/models?limit=1"])
        XCTAssertEqual(vault.key, Self.key)
        await app.shutdown()
    }

    func testAQuestionNeverChecksTheKey() async throws {
        let app = try app(CountedAPI.session(.init()))
        try await ask(app)
        XCTAssertEqual(CountedAPI.asked.map(\.method), ["POST"])
        await app.shutdown()
    }

    func testAMessageFromBeforeGoesWhenItIsSaved() async throws {
        let app = try app(CountedAPI.session(.init()), vault: Vault(nil))
        app.fail("Something went wrong before.")
        _ = await app.checkAndSaveKey(Self.key)
        XCTAssertEqual(app.phase, .idle)
        await app.shutdown()
    }

    // MARK: The field

    private func field(in view: NSView) -> NSTextField? { view as? NSTextField ?? view.subviews.lazy.compactMap { self.field(in: $0) }.first }

    /// Types a key into the panel's own field, in a window that is never shown, and presses Return.
    private func typeKey(_ app: AppState) async throws -> NSWindow {
        let content = NSHostingView(rootView: KeySection(state: app, isNext: true).frame(width: 284))
        let window = NSPanel(contentRect: CGRect(x: 0, y: 0, width: 284, height: 200), styleMask: .borderless, backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        window.contentView = content
        content.layoutSubtreeIfNeeded()
        let field = try XCTUnwrap(field(in: content))
        XCTAssertTrue(window.makeFirstResponder(field))
        let editor = try XCTUnwrap(field.currentEditor() as? NSTextView)
        editor.insertText(Self.key, replacementRange: NSRange(location: NSNotFound, length: 0))
        try await Task.sleep(for: .milliseconds(50))
        editor.doCommand(by: #selector(NSResponder.insertNewline(_:)))
        return window
    }

    func testARefusedKeyStaysInTheField() async throws {
        let app = try app(CountedAPI.session(.init(status: 401)), vault: Vault(nil))
        let window = try await typeKey(app)
        try await eventually("it was refused") { app.phase == .failed(KeyRefused().localizedDescription) }
        try await Task.sleep(for: .milliseconds(100))
        XCTAssertEqual(field(in: try XCTUnwrap(window.contentView))?.stringValue, Self.key)
        await app.shutdown()
    }

    func testAGoodKeyIsGoneFromTheField() async throws {
        let vault = Vault(nil)
        let app = try app(CountedAPI.session(.init()), vault: vault)
        let window = try await typeKey(app)
        try await eventually("it was saved") { vault.key == Self.key }
        try await Task.sleep(for: .milliseconds(100))
        window.contentView?.layoutSubtreeIfNeeded()
        XCTAssertNil(field(in: try XCTUnwrap(window.contentView)))
        await app.shutdown()
    }
}
