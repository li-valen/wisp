import CoreGraphics
import WispHandsCore
import XCTest
@testable import WispHands

/// Whole tasks: whose clipboard it is, and who gets to see what was opened.
@MainActor
final class WholeTaskTheirsTests: XCTestCase {
    private let area = CGRect(x: 100, y: 100, width: 800, height: 600)
    private let button = CGRect(x: 100, y: 20, width: 120, height: 24)

    // MARK: - The clipboard

    /// They copy a password in their own app while a click of Wisp's settles.
    func testWhatTheyCopyDuringAStepIsNotPasted() async throws {
        let mac = FakeMac(), pasted = CallNotes(), copy = KeyChord(.character("c"), .command)
        let notes = mac.addApp("Notes", "com.apple.Notes", window: "Groceries", shortcuts: [
            KeyChord(.character("v"), .command): { _ in pasted.all.append("pasted") },
        ])
        mac.putFocus(on: mac.add("AXTextArea", "Note", at: area, in: notes))
        mac.add("AXButton", "Bold", at: button, in: notes) {
            $0.act = { mac in DispatchQueue.global().asyncAfter(deadline: .now() + 0.02) { mac.personPresses(copy) } }
        }
        mac.putFocus(on: mac.add("AXTextArea", "Letter", at: area, in: mac.addApp("Pages", "com.apple.iWork.Pages", window: "Letter")))
        let kit = WholeTaskKit(mac, model: ScriptedModel { turn, message, write in
            guard turn == 1 else { return write("You have copied something.") }
            write("@do key cmd+c\n")
            try await Task.sleep(for: .milliseconds(300))
            mac.personGoes(to: "Pages")
            write("@do click \(message.id(of: "button \"Bold\""))\n@do key cmd+v\n")
        })
        _ = try await kit.run("Copy it into the note")
        XCTAssertEqual(mac.copies, 2)
        XCTAssertEqual(pasted.all, [])
        XCTAssertTrue(kit.model.messages[1].hasPrefix("Steps: 1-2 done, 3 failed (they copied something"), kit.model.messages[1])
    }

    /// They type on once their keyboard is theirs again. That does not make what Wisp has copied theirs.
    func testWhatWispHasCopiedStaysItsOwnWhileTheyType() async throws {
        let mac = FakeMac(), pasted = CallNotes(), button = button
        let notes = mac.addApp("Notes", "com.apple.Notes", window: "Groceries", shortcuts: [
            KeyChord(.character("v"), .command): { _ in pasted.all.append("pasted") },
        ])
        mac.putFocus(on: mac.add("AXTextArea", "Note", at: area, in: notes))
        mac.add("AXButton", "Copy link", at: button, in: notes) { $0.act = { $0.copies += 1 } }
        let letter = mac.add("AXTextArea", "Letter", at: area, in: mac.addApp("Pages", "com.apple.iWork.Pages", window: "Letter"))
        mac.putFocus(on: letter)
        let kit = WholeTaskKit(mac, model: ScriptedModel { turn, message, write in
            guard turn == 1 else { return write("Hm.") }
            mac.personGoes(to: "Pages")
            mac.personRests()
            write("@do click \(message.id(of: "button \"Copy link\""))\n")
            try await Task.sleep(for: .milliseconds(150))
            mac.personTypes("Dear Ann")
            write("@do key cmd+v\n@do done \"There.\"\n")
        })
        let outcome = try await kit.run("Put the link into the note")
        XCTAssertEqual(outcome, .done("There."))
        XCTAssertEqual(pasted.all, ["pasted"])
    }
}
