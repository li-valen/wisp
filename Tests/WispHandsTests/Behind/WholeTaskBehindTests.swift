import CoreGraphics
import WispHandsCore
import XCTest
@testable import WispHands

/// Whole tasks with shortcuts and menu items in an app that the person has left.
@MainActor
final class WholeTaskBehindTests: XCTestCase {
    private struct Desk {
        let mac = FakeMac(), done = CallNotes()
        let finder, letter: MacNode

        init() {
            finder = mac.addApp("Finder", "com.apple.finder", window: "Downloads")
            letter = mac.add("AXTextArea", "Letter", at: CGRect(x: 100, y: 100, width: 800, height: 600), in: mac.addApp("Pages", "com.apple.iWork.Pages", window: "Letter"))
            mac.putFocus(on: letter)
            item("New Folder", "cmd+shift+n")
            item("Empty Trash…", "cmd+shift+delete")
        }

        private func item(_ title: String, _ shortcut: String) {
            let (done, finder) = (done, finder)
            let node = mac.addItem(title, KeyChord(parsing: shortcut), to: "File") { mac in
                done.all.append(title)
                mac.change(finder) { $0.title = "Did \(title)" }
            }
            if shortcut.hasSuffix("delete") { mac.change(node) { $0.letter = "\u{8}" } }
        }
    }

    private func kit(_ desk: Desk, _ steps: String, leaves: @escaping FakeMac.Action) -> WholeTaskKit {
        WholeTaskKit(desk.mac, model: ScriptedModel { turn, _, write in
            guard turn == 1 else { return write("That is all.") }
            leaves(desk.mac)
            write(steps)
        })
    }

    func testAShortcutWorksBehindAndOnAnotherDesktop() async throws {
        for isFarAway in [false, true] {
            let desk = Desk()
            let kit = kit(desk, "@do key cmd+shift+n\n@do done \"There is a new folder.\"\n") { mac in
                mac.personGoes(to: "Pages")
                if isFarAway { mac.moveToAnotherDesktop(desk.finder) }
                mac.personTypes("Dear Ann")
            }
            let outcome = try await kit.run("Make a new folder")
            XCTAssertEqual(outcome, .done("There is a new folder."))
            XCTAssertEqual(desk.done.all, ["New Folder"])
            XCTAssertEqual(desk.mac.loans, [])
            XCTAssertEqual(desk.mac.frontName, "Pages")
            XCTAssertEqual(desk.mac.value(desk.letter), "Dear Ann")
        }
    }

    func testAShortcutIsAskedAboutByTheNameOfItsItem() async throws {
        for answer in [true, false] {
            let desk = Desk(), questions = CallNotes()
            let kit = kit(desk, "@do key cmd+shift+delete\n@do done \"It is empty.\"\n") { $0.personGoes(to: "Pages") }
            kit.stage.onConfirm = { question in
                XCTAssertEqual(desk.done.all, [])
                questions.all.append(question.text)
                return answer
            }
            let outcome = try await kit.run("Empty the trash")
            XCTAssertEqual(questions.all, ["“Empty Trash…” in Finder deletes this for good. Go ahead?"])
            XCTAssertEqual(outcome, answer ? .done("It is empty.") : .stopped(.declined))
            XCTAssertEqual(desk.done.all, answer ? ["Empty Trash…"] : [])
        }
    }
}
