import CoreGraphics
import WispHandsCore
import XCTest
@testable import WispHands

/// A form is done with the reply that fills it in: whether the fields hold what was typed, Wisp sees for itself.
@MainActor
final class WholeTaskFormTests: XCTestCase {
    private let mac = FakeMac()

    private func form(_ names: [String]) -> [MacNode] {
        let window = mac.addApp("Safari", "com.apple.Safari", window: "Registration")
        let page = mac.add("AXWebArea", at: CGRect(x: 0, y: 80, width: 1200, height: 800), in: window)
        return names.enumerated().map { index, name in
            mac.add("AXTextField", name, at: CGRect(x: 100, y: 120 + Double(index) * 40, width: 300, height: 28), in: page) { $0.value = "" }
        }
    }

    private func kit(_ texts: [(name: String, text: String)], then: String = "", isLast: Bool = true) -> WholeTaskKit {
        WholeTaskKit(mac, model: ScriptedModel { turn, message, write in
            guard turn == 1 else { return write("@do done \"I looked.\"\n") }
            write(texts.map { "@do type \(message.id(of: "field \"\($0.name)\"")) \"\($0.text)\"\n" }.joined() + then + "@do done \"All filled in.\"\n")
        })
    }

    func testAFullFormNeedsNoSecondLook() async throws {
        let fields = form(["Name", "City", "Phone"])
        let kit = kit([("Name", "Nora Vale"), ("City", "Norhaven"), ("Phone", "555 0142")])
        let outcome = try await kit.run("Fill this in")
        XCTAssertEqual(outcome, .done("All filled in."))
        XCTAssertEqual(fields.map(mac.value), ["Nora Vale", "Norhaven", "555 0142"])
        XCTAssertEqual(kit.model.messages.count, 1)
    }

    /// The page writes the number its own way.
    func testAnotherWayOfWritingItIsTheSame() async throws {
        let phone = form(["Name", "Phone"])[1]
        mac.reacts { mac in if mac.value(phone) == "555 0142" { mac.items[phone.id]?.value = "(555) 01-42" } }
        let outcome = try await kit([("Phone", "555 0142"), ("Name", "Nora")]).run("Fill this in")
        XCTAssertEqual(outcome, .done("All filled in."))
    }

    /// Nothing is said to be done that is not.
    func testAFieldThatIsEmptyAgainBringsALook() async throws {
        let city = form(["City", "Name"])[0]
        mac.reacts { mac in if mac.value(city) == "Norhaven" { mac.items[city.id]?.value = "" } }
        let kit = kit([("City", "Norhaven"), ("Name", "Nora")])
        let outcome = try await kit.run("Fill this in")
        XCTAssertEqual(outcome, .done("I looked."))
        XCTAssertTrue(kit.model.messages[1].hasPrefix("Steps: 1-2 done, 3 failed (\(HandsFailure.notFilledIn.note))."), kit.model.messages[1])
        XCTAssertFalse(kit.stage.heard.contains("All filled in."))
    }

    /// A search empties its field, and that is no sign of anything.
    func testWhatWasDoneAfterwardsMayEmptyIt() async throws {
        let name = form(["Search"])[0]
        mac.apps["Safari"]?.shortcuts[KeyChord(.named(.enter))] = { mac in mac.items[name.id]?.value = "" }
        let outcome = try await kit([("Search", "Nora")], then: "@do key return safe\n").run("Search for Nora")
        XCTAssertEqual(outcome, .done("All filled in."))
    }
}
