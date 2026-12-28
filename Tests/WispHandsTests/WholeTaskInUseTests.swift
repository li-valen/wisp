import CoreGraphics
import WispHandsCore
import XCTest
@testable import WispHands

/// The window of the task is the one that they write in. What Wisp brings up there has their keys for a moment at most.
@MainActor
final class WholeTaskInUseTests: XCTestCase {
    private let area = CGRect(x: 100, y: 100, width: 800, height: 600)
    private let mac = FakeMac(), new = KeyChord(.character("n"), .command)
    private var essay = MacNode(mac: FakeMac(), id: 0), body = CallNotes()

    private nonisolated static func opens(_ title: String, in app: String, _ area: CGRect) -> FakeMac.Action {
        { mac in
            let window = mac.openWindow(title, in: app)
            mac.putFocus(on: mac.add("AXTextArea", "Body", at: area, in: window))
            mac.bringUp(window.id)
        }
    }

    override func setUp() async throws {
        let paper = mac.addApp("Pages", "com.apple.iWork.Pages", window: "Essay", shortcuts: [new: Self.opens("Untitled", in: "Pages", area)])
        essay = mac.add("AXTextArea", "Essay", at: area, in: paper)
        mac.add("AXButton", "New", at: CGRect(x: 100, y: 20, width: 120, height: 24), in: paper) { [area] in $0.act = Self.opens("Untitled", in: "Pages", area) }
        mac.putFocus(on: essay)
    }

    private var letter: String { mac.lock.withLock { mac.items.values.first { $0.title == "Body" }?.value ?? "" } }

    /// "Write a letter to Ann in a new document", by the shortcut or a button, and they write on in the essay.
    func testANewDocumentLeavesTheirKeysInTheEssay() async throws {
        for step in ["key cmd+n", "click"] {
            let mac = mac
            mac.change(essay) { $0.value = "" }
            let kit = WholeTaskKit(mac, model: ScriptedModel { turn, message, write in
                if turn == 1 { mac.personTypes("One ") }
                let act = step == "click" ? "click \(message.id(of: "button \"New\""))" : step
                write("Sure.\n@do \(act)\n")
                if turn == 1 { return }  // they have used the window, so Claude looks once more
                XCTAssertEqual(turn, 2)
                try await Task.sleep(for: .milliseconds(500))
                mac.personTypes("two ")
                mac.personRests()
                write("@do type \"Dear Ann\"\n@do done \"The letter is there.\"\n")
            })
            let outcome = try await kit.run("Write a letter to Ann in a new document")
            XCTAssertEqual(outcome, .done("The letter is there."), step)
            mac.personTypes("three")
            XCTAssertEqual(mac.value(essay), "One two three", step)
            XCTAssertEqual(letter, "Dear Ann", step)
            for window in mac.lock.withLock({ mac.apps["Pages"]?.windows ?? [] }).dropFirst() { mac.closeWindow(MacNode(mac: mac, id: window)) }
        }
    }

    /// Somebody who only watches sees the new document, and its text as it is written.
    func testSomebodyWhoWatchesSeesTheNewDocument() async throws {
        let mac = mac
        let kit = WholeTaskKit(mac, model: ScriptedModel { _, _, write in write("Sure.\n@do key cmd+n\n@do type \"Dear Ann\"\n@do done \"There.\"\n") })
        _ = try await kit.run("Write a letter to Ann in a new document")
        XCTAssertEqual(mac.lock.withLock { mac.apps["Pages"]?.window.flatMap { mac.items[$0]?.title } }, "Untitled")
        XCTAssertEqual(mac.loans, [], "Nothing had to be borrowed")
    }

    /// It takes longer than their keys can be held back.
    func testADocumentThatOpensLateGivesTheKeysBack() async throws {
        let mac = mac, area = area
        mac.lock.withLock {
            mac.apps["Pages"]?.shortcuts[new] = { mac in
                DispatchQueue.global().asyncAfter(deadline: .now() + 0.4) { mac.lock.withLock { Self.opens("Untitled", in: "Pages", area)(mac) } }
            }
        }
        let kit = WholeTaskKit(mac, model: ScriptedModel { turn, _, write in
            if turn == 1 { mac.personTypes("One ") }
            if turn > 2 { return write("There.") }
            write("@do key cmd+n\n")
            if turn == 2 { write("@do wait 0.4\n") }
        })
        _ = try await kit.run("Write a letter to Ann in a new document")
        mac.personTypes("two")
        XCTAssertEqual(mac.value(essay), "One two")
    }

    /// It stays open for Claude to look into, so nothing may close it.
    func testAMenuThatIsOpenedStaysOpen() async throws {
        let mac = mac, paper = try XCTUnwrap(mac.lock.withLock { mac.apps["Pages"]?.window })
        mac.add("AXPopUpButton", "Style", at: CGRect(x: 300, y: 20, width: 120, height: 24), in: MacNode(mac: mac, id: paper)) {
            $0.act = { $0.openMenu(at: CGPoint(x: 300, y: 44), ["Title", "Body"]) { _, _ in } }
        }
        let kit = WholeTaskKit(mac, model: ScriptedModel { turn, message, write in
            if turn == 1 { mac.personTypes("One ") }
            write(message.contains("item \"Title\"") ? "I see it." : "@do click \(message.id(of: "popup \"Style\""))\n")
        })
        let outcome = try await kit.run("Which styles are there?")
        XCTAssertEqual(outcome, .answered)
        XCTAssertFalse(mac.loans.contains("hold"))
    }
}
