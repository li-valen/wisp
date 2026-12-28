import CoreGraphics
import WispHandsCore
import XCTest
@testable import WispHands

/// Wisp works in one window of an app, and the essay is another one of the same app. Whoever comes back to that app finds the essay.
@MainActor
final class WholeTaskReturnTests: XCTestCase {
    private let area = CGRect(x: 100, y: 100, width: 800, height: 600)
    private let mac = FakeMac(), save = KeyChord(.character("s"), .command), saved = CallNotes()

    private func text(_ name: String, in window: MacNode) -> MacNode {
        let node = mac.add("AXTextArea", name, at: area, in: window)
        mac.putFocus(on: node)
        return node
    }

    private struct Desk { let list, items, essay: MacNode }

    /// They have asked about the list, and then gone on with the essay beside it.
    private func desk() -> Desk {
        let list = mac.addApp("TextEdit", "com.apple.TextEdit", window: "Shopping", shortcuts: [save: { [saved] _ in saved.all.append("saved") }])
        let items = text("Items", in: list), essay = text("Essay", in: mac.openWindow("Essay", in: "TextEdit"))
        mac.addApp("Safari", "com.apple.Safari", window: "Source")
        mac.bringUp(list.id)
        return Desk(list: list, items: items, essay: essay)
    }

    private func run(_ steps: String, on desk: Desk, turns: Int = 1, after: @escaping @Sendable (FakeMac) async throws -> Void = { _ in }) async throws -> HandsOutcome {
        let kit = WholeTaskKit(mac, model: ScriptedModel { [mac] turn, _, write in
            guard turn == 1 else { return write("There.") }
            mac.personClicks(desk.essay)
            mac.personTypes("One ")
            mac.personGoes(to: "Safari")
            mac.personRests()
            write(steps)
        })
        let person = Task { [mac] in
            while mac.frontName != "Safari" { try await Task.sleep(for: .milliseconds(5)) }
            try await after(mac)
        }
        let end = try await kit.run("Put milk on this list")
        try await person.value
        XCTAssertEqual(kit.model.messages.count, turns, "What they typed in the essay is no news about the list")
        return end
    }

    func testTheEssayHasTheKeysAgainAfterATask() async throws {
        let desk = desk()
        let outcome = try await run("@do type \"Milk\"\n@do done \"Milk is on it.\"\n", on: desk)
        XCTAssertEqual(outcome, .done("Milk is on it."))
        XCTAssertEqual(mac.frontName, "Safari")
        mac.personReturns(to: "TextEdit")
        mac.personTypes("two")
        XCTAssertEqual([mac.value(desk.essay), mac.value(desk.items)], ["One two", "Milk"])
    }

    func testAndAfterAStepThatHasBorrowedTheFront() async throws {
        let desk = desk()
        _ = try await run("@do key cmd+s\n@do done \"Saved.\"\n", on: desk)
        XCTAssertEqual(saved.all, ["saved"])
        mac.personReturns(to: "TextEdit")
        mac.personTypes("two")
        XCTAssertEqual([mac.value(desk.essay), mac.value(desk.items)], ["One two", ""])
    }

    /// In a page of Chromium a click takes the keys, sent to the process.
    func testAndAfterAFormInTheirBrowser() async throws {
        let form = mac.addApp("Chrome", "com.google.Chrome", window: "Form", isChromium: true), frame = CGRect(x: 0, y: 80, width: 1200, height: 800)
        let name = mac.add("AXTextField", "Name", at: CGRect(x: 100, y: 140, width: 200, height: 24), in: mac.add("AXWebArea", at: frame, in: form))
        let essay = text("Essay", in: mac.add("AXWebArea", at: frame, in: mac.openWindow("Essay - Google Docs", in: "Chrome")))
        mac.addApp("Preview", "com.apple.Preview", window: "Source.pdf")
        mac.bringUp(form.id)
        let kit = WholeTaskKit(mac, model: ScriptedModel { [mac] _, message, write in
            mac.personClicks(essay)
            mac.personTypes("One ")
            mac.personGoes(to: "Preview")
            write("@do type \(message.id(of: "field \"Name\"")) \"Robin\"\n@do done \"Filled in.\"\n")
        })
        _ = try await kit.run("Fill in this form")
        mac.personReturns(to: "Chrome")
        mac.personTypes("two")
        XCTAssertEqual([mac.value(essay), mac.value(name)], ["One two", "Robin"])
    }

    func testWhoeverComesBackEarlierFindsItAtOnce() async throws {
        let desk = desk()
        _ = try await run("@do type \"Milk\"\n@do wait 0.6\n@do done \"There.\"\n", on: desk, turns: 1) { mac in
            try await Task.sleep(for: .milliseconds(300))
            mac.personReturns(to: "TextEdit")
            try await Task.sleep(for: .milliseconds(60))  // nobody types sooner than that after cmd+tab
            mac.personTypes("two")
        }
        XCTAssertEqual([mac.value(desk.essay), mac.value(desk.items)], ["One two", "Milk"])
    }

    /// They want to see what Wisp does there.
    func testWhoeverClicksOnWispsWindowStaysThere() async throws {
        let desk = desk()
        _ = try await run("@do type \"Milk\"\n@do wait 0.6\n", on: desk, turns: 2) { mac in
            try await Task.sleep(for: .milliseconds(300))
            mac.personMoves(to: CGPoint(x: 500, y: 400))
            mac.personClicks(desk.items)
            try await Task.sleep(for: .milliseconds(100))
        }
        XCTAssertEqual(mac.lock.withLock { mac.apps["TextEdit"]?.window }, desk.list.id)
        XCTAssertEqual(mac.frontName, "TextEdit")
    }

    /// Nothing is moved for somebody who was in no other window.
    func testAnAppWithOneWindowIsLeftAsItIs() async throws {
        let note = text("Note", in: mac.addApp("Notes", "com.apple.Notes", window: "Groceries"))
        mac.addApp("Safari", "com.apple.Safari", window: "Source")
        let kit = WholeTaskKit(mac, model: ScriptedModel { [mac] _, _, write in
            mac.personGoes(to: "Safari")
            write("@do type \"Milk\"\n@do done \"There.\"\n")
        })
        _ = try await kit.run("Add milk")
        mac.personReturns(to: "Notes")
        mac.personTypes(" and eggs")
        XCTAssertEqual(mac.value(note), "Milk and eggs")
    }
}
