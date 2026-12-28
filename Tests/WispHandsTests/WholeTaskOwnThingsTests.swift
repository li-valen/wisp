import CoreGraphics
import WispHandsCore
import XCTest
@testable import WispHands

/// Things of the person's that a task must not take while they go on working: the tab that they have gone to, what they have copied, and a yes that they have
/// given already.
@MainActor
final class WholeTaskOwnThingsTests: XCTestCase {
    private let area = CGRect(x: 100, y: 100, width: 800, height: 600), top = CGRect(x: 100, y: 20, width: 120, height: 24)
    private let mac = FakeMac(), copy = KeyChord(.character("c"), .command)

    private func text(_ name: String, in window: MacNode) -> MacNode {
        let node = mac.add("AXTextArea", name, at: area, in: window)
        mac.putFocus(on: node)
        return node
    }

    // MARK: - Another tab

    private struct Tabs { let window, trains, essay: MacNode }

    private func tabs() -> Tabs {
        let window = mac.addApp("Safari", "com.apple.Safari", window: "Trains")
        let trains = text("Trains", in: window), essay = mac.add("AXTextArea", "Essay", at: area, in: window)
        mac.add("AXRadioButton", "Trains", at: top, in: window) {
            $0.subrole = "AXTabButton"
            $0.act = { mac in mac.putFocus(on: trains); mac.change(window) { $0.title = "Trains" } }
        }
        return Tabs(window: window, trains: trains, essay: essay)
    }

    /// They ask about the trains, press cmd+2 and write their essay there.
    func testTheTabThatTheyHaveGoneToIsLeftAlone() async throws {
        let mac = mac, tabs = tabs()
        let kit = WholeTaskKit(mac, model: ScriptedModel { turn, message, write in
            switch turn {
            case 1:
                mac.personPresses(KeyChord(.character("2"), .command))
                mac.putFocus(on: tabs.essay)
                mac.change(tabs.window) { $0.title = "(1) Essay" }
                mac.personTypes("One ")
                write("@do type \(message.id(of: "area \"Trains\"")) \"Lisbon\"\n")
            case 2: write("@do click \(message.id(of: "tab \"Trains\""))\n")
            case 3: write("@do key cmd+1\n")
            default: write("Your essay is in front now. I leave it alone.")
            }
        })
        _ = try await kit.run("Look up the trains to Lisbon")
        mac.personTypes("two")
        XCTAssertEqual([mac.value(tabs.essay), mac.value(tabs.trains)], ["One two", ""])
        for message in kit.model.messages.dropFirst() { XCTAssertTrue(message.contains("They have gone to another tab"), message) }
        for message in kit.model.messages.dropFirst(2) { XCTAssertTrue(message.hasPrefix("Steps: 1 failed (that would change the tab they work in"), message) }
        XCTAssertEqual(kit.model.messages.count, 4)
    }

    /// The page has another title because of the step, or by itself. That is nobody's tab but the task's.
    func testATitleThatChangesIsNoOtherTab() async throws {
        let mac = mac, tabs = tabs()
        mac.add("AXButton", "Search", at: CGRect(x: 300, y: 20, width: 120, height: 24), in: tabs.window) { $0.act = { mac in mac.change(tabs.window) { $0.title = "Trains to Lisbon" } } }
        let kit = WholeTaskKit(mac, model: ScriptedModel { turn, message, write in
            switch turn {
            case 1: write("@do click \(message.id(of: "button \"Search\""))\n")
            case 2:
                mac.change(tabs.window) { $0.title = "News" }
                write("@do scroll down 1\n")
            case 3: write("@do click \(message.id(of: "tab \"Trains\""))\n@do done \"There.\"\n")
            default: XCTFail("turn \(turn)")
            }
        })
        let outcome = try await kit.run("Look up the trains to Lisbon")
        XCTAssertEqual(outcome, .done("There."))
        XCTAssertFalse(kit.model.messages.contains { $0.contains("another tab") })
    }

    /// They only had a look there, and are back.
    func testOnceTheyAreBackTheTabIsWispsToUse() async throws {
        let mac = mac, tabs = tabs()
        let goes = { @Sendable (title: String) in
            mac.personPresses(KeyChord(.character("2"), .command))
            mac.change(tabs.window) { $0.title = title }
            mac.personRests()
        }
        let kit = WholeTaskKit(mac, model: ScriptedModel { turn, message, write in
            if turn == 1 { goes("Essay") } else if turn == 2 { goes("Trains") }
            write(turn < 4 ? "@do click \(message.id(of: "tab \"Trains\""))\n" : "Hm.")
        })
        _ = try await kit.run("Look up the trains to Lisbon")
        XCTAssertTrue(kit.model.messages[1].contains("another tab"), kit.model.messages[1])
        XCTAssertFalse(kit.model.messages[2].contains("another tab"), kit.model.messages[2])
        XCTAssertTrue(kit.model.messages[3].hasPrefix("Steps: all done."), kit.model.messages[3])
    }

    // MARK: - What they have copied

    // MARK: - A yes

}
