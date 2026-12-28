import CoreGraphics
import WispHandsCore
import XCTest
@testable import WispHands

/// Choosing from a pop-up button in one step: `@do type e2 "Blue"`.
@MainActor
final class PopUpTests: XCTestCase {
    private let escape = KeyChord(.named(.escape))

    /// A shop with a pop-up button for the color, in front, and Pages with a letter that the person writes.
    private struct Desk {
        let mac = FakeMac()
        let shop, color, letter: MacNode

        init(_ kind: FakeMac.PopUpKind = .native, _ colors: [String] = ["Red", "Dark green", "Dark blue", "Blue"]) {
            let isPage = kind != .native, row = CGRect(x: 100, y: 200, width: 200, height: 24)
            shop = mac.addApp("Shop", "com.example.shop", window: "Shirt", isChromium: kind == .chrome)
            let page = isPage ? mac.add("AXWebArea", at: CGRect(x: 0, y: 80, width: 1200, height: 800), in: shop) : shop
            color = mac.addPopUp("Color", colors, as: kind, at: row, in: page)
            let pages = mac.addApp("Pages", "com.apple.iWork.Pages", window: "Letter")
            letter = mac.add("AXTextArea", "Letter", at: CGRect(x: 100, y: 100, width: 800, height: 600), in: pages)
            mac.putFocus(on: letter)
        }

        func goAway() {
            mac.personGoes(to: "Pages")
            mac.personRests()
        }
    }

    /// What the next turn says about the one step, and what was posted for it.
    private func choosing(_ title: String, _ desk: Desk, isBehind: Bool = false, times: Int = 1) async throws -> String {
        let kit = WholeTaskKit(desk.mac, model: ScriptedModel { turn, message, write in
            guard turn == 1 else { return write("I see.") }
            if isBehind { desk.goAway() }
            write(String(repeating: "@do type \(message.id(of: "popup")) \"\(title)\"\n", count: times))
        })
        _ = try await kit.run("Take the blue one")
        XCTAssertNil(desk.mac.lock.withLock { desk.mac.menu }, "no menu stays open")
        XCTAssertEqual(desk.mac.frontName, isBehind ? "Pages" : "Shop")
        XCTAssertEqual(desk.mac.value(desk.letter), "")
        return kit.model.messages.last?.split(separator: "\n").first.map(String.init) ?? ""
    }

    // MARK: - From a menu

    func testAChoiceIsPickedInOneStep() async throws {
        for kind in [FakeMac.PopUpKind.native, .safari] {
            for isBehind in [false, true] {
                let desk = Desk(kind), result = try await choosing("blue", desk, isBehind: isBehind)
                XCTAssertEqual(result, "Steps: all done.", "\(kind)")
                XCTAssertEqual(desk.mac.value(desk.color), "Blue", "and not the one that only ends like it")
                XCTAssertEqual(desk.mac.posted, [], "the button and the item are pressed")
                XCTAssertEqual(desk.mac.loans.first, isBehind ? "hold" : nil, "\(kind)")
            }
        }
    }

    func testAChoiceThatIsNotThereClosesTheMenu() async throws {
        for isBehind in [false, true] {
            let desk = Desk(), result = try await choosing("Dark", desk, isBehind: isBehind)
            XCTAssertEqual(result, "Steps: 1 failed (no such menu item).", "a beginning is not enough")
            XCTAssertEqual(desk.mac.value(desk.color), "Red")
            XCTAssertEqual(desk.mac.postedToScreen, [.keyDown(escape), .keyUp(escape)])
        }
    }

    func testAnItemThatIsDimmedIsNotChosen() async throws {
        let desk = Desk()
        desk.mac.onMenu = { mac in
            for (id, item) in mac.items where item.title == "Blue" { mac.items[id]?.isEnabled = false }
        }
        let result = try await choosing("Blue", desk)
        XCTAssertEqual(result, "Steps: 1 failed (dimmed).")
    }

    /// It would keep their keyboard.
    func testAStopClosesTheMenu() async throws {
        let desk = Desk(), mac = desk.mac
        let kit = WholeTaskKit(mac, model: ScriptedModel { _, message, write in write("@do type \(message.id(of: "popup")) \"Blue\"\n") })
        let loop = kit.loop
        // The menu is there, but nothing in it yet.
        mac.onMenu = { mac in
            for id in mac.items.keys where mac.items[id]?.role == "AXMenuItem" { mac.remove(id) }
            Task { @MainActor in loop.stop(.escape) }
        }
        let outcome = try await kit.run("Take the blue one")
        XCTAssertEqual(outcome, .stopped(.escape))
        XCTAssertNil(mac.lock.withLock { mac.menu })
    }

    /// Their letters are for their own text, and not for a menu that Wisp has open.
    func testAKeyWhileTheMenuIsOpenClosesItAndReachesTheirApp() async throws {
        let desk = Desk(), mac = desk.mac
        mac.onMenu = { mac in
            for id in mac.items.keys where mac.items[id]?.role == "AXMenuItem" { mac.remove(id) }
            mac.personTypes("a")
        }
        let kit = WholeTaskKit(mac, model: ScriptedModel { turn, message, write in
            guard turn == 1 else { return write("I see.") }
            desk.goAway()
            write("@do type \(message.id(of: "popup")) \"Blue\"\n")
        })
        _ = try await kit.run("Take the blue one")
        XCTAssertTrue(kit.model.messages[1].hasPrefix("Steps: 1 failed (it had to give the keyboard back"), kit.model.messages[1])
        XCTAssertNil(mac.lock.withLock { mac.menu })
        XCTAssertEqual([mac.value(desk.letter), mac.value(desk.color)], ["a", "Red"])
    }

    /// Another desktop has no loan.
    func testOnAnotherDesktopNothingIsChosenFromAMenu() async throws {
        let desk = Desk(), mac = desk.mac
        let kit = WholeTaskKit(mac, model: ScriptedModel { turn, message, write in
            guard turn == 1 else { return write("I see.") }
            mac.moveToAnotherDesktop(desk.shop)
            desk.goAway()
            write("@do type \(message.id(of: "popup")) \"Blue\"\n")
        })
        _ = try await kit.run("Take the blue one")
        XCTAssertTrue(kit.model.messages[1].hasPrefix("Steps: 1 failed (needs its window in front"), kit.model.messages[1])
        XCTAssertEqual(mac.loans, [])
    }

    func testAPixelOnAPopUpWorksAsWell() async throws {
        for isBehind in [false, true] {
            let desk = Desk()
            let kit = WholeTaskKit(desk.mac, model: ScriptedModel { turn, _, write in
                guard turn == 1 else { return write("I see.") }
                if isBehind { desk.goAway() }
                write("@do type 150 210 \"Blue\"\n")
            })
            _ = try await kit.run("Take the blue one")
            XCTAssertTrue(kit.model.messages[1].hasPrefix("Steps: all done."), kit.model.messages[1])
            XCTAssertEqual(desk.mac.value(desk.color), "Blue")
        }
    }

    // MARK: - In a page of Chrome

    func testInAPageOfChromeLettersChooseWithoutAMenu() async throws {
        for isBehind in [false, true] {
            let desk = Desk(.chrome), result = try await choosing("dark blue", desk, isBehind: isBehind)
            XCTAssertEqual(result, "Steps: all done.")
            XCTAssertEqual(desk.mac.value(desk.color), "Dark blue")
            XCTAssertEqual(desk.mac.posted, "Dark blue".map { .text(String($0)) }, "one by one, and spelled as it is there")
            XCTAssertEqual(desk.mac.postedToScreen, [])
            XCTAssertEqual(desk.mac.loans, [])
        }
    }

    /// The letters of something else would choose what begins like it.
    func testInAPageOfChromeAChoiceThatIsNotThereChangesNothing() async throws {
        let desk = Desk(.chrome), result = try await choosing("Dark red", desk, isBehind: true)
        XCTAssertEqual(result, "Steps: 1 failed (no such menu item).")
        XCTAssertEqual([desk.mac.value(desk.color), "\(desk.mac.posted)"], ["Red", "[]"])
    }

    /// Two in a row are two words, and the second one is not spelled into the first.
    func testTwoChoicesInTheSamePopUpAreTwoWords() async throws {
        let desk = Desk(.chrome)
        let kit = WholeTaskKit(desk.mac, model: ScriptedModel { _, message, write in
            let button = message.id(of: "popup")
            write("@do type \(button) \"Blue\"\n@do type \(button) \"Dark green\"\n@do done \"Green.\"\n")
        })
        let begin = ContinuousClock.now
        let outcome = try await kit.run("The blue one. No, the green one")
        XCTAssertEqual(outcome, .done("Green."))
        XCTAssertEqual(desk.mac.value(desk.color), "Dark green")
        XCTAssertGreaterThan(begin.duration(to: .now), .milliseconds(1_000))
    }

    /// "Blue jeans" comes first, so letters can never get to "Blue". It has to show what it showed before then.
    func testWhatLettersCannotChooseIsLeftAsItWas() async throws {
        let desk = Desk(.chrome, ["Red", "Blue jeans", "Blue"]), result = try await choosing("Blue", desk, isBehind: true)
        XCTAssertEqual(result, "Steps: 1 failed (no such menu item).")
        XCTAssertEqual(desk.mac.value(desk.color), "Red")
    }

    func testWhatIsChosenAlreadyNeedsNoLetters() async throws {
        let desk = Desk(.chrome), result = try await choosing("red", desk, isBehind: true)
        XCTAssertEqual([result, "\(desk.mac.posted)"], ["Steps: all done.", "[]"])
    }

    /// Without the focus the letters would go to the field that had the cursor before.
    func testAPopUpThatDoesNotTakeTheFocusGetsNoLetters() async throws {
        let desk = Desk(.chrome)
        desk.mac.change(desk.color) { $0.wantsClick = true }
        let result = try await choosing("Blue", desk)
        XCTAssertEqual([result, "\(desk.mac.posted)"], ["Steps: 1 failed (no such menu item).", "[]"])
    }

    // MARK: - What it counts as

    func testAChoiceThatDeletesForGoodAsks() async throws {
        let desk = Desk(.native, ["Archive", "Delete forever"]), asked = CallNotes()
        let kit = WholeTaskKit(desk.mac, model: ScriptedModel { _, message, write in write("@do type \(message.id(of: "popup")) \"Delete forever\"\n") })
        kit.stage.onConfirm = { question in
            asked.all.append(question.text)
            return false
        }
        let outcome = try await kit.run("Clean up")
        XCTAssertEqual(outcome, .stopped(.declined))
        XCTAssertEqual(asked.all, ["“Delete forever” in Shop deletes this for good. Go ahead?"])
        XCTAssertEqual(desk.mac.value(desk.color), "Archive")
    }

    /// Items such as "Other…" do that. Behind, the task goes on there.
    func testAWindowThatAChoiceBringsUpIsTheOneOfTheTask() async throws {
        let desk = Desk(.native, ["Red", "Other…"]), mac = desk.mac
        mac.reacts { mac in
            guard mac.value(desk.color) == "Other…", mac.apps["Shop"]?.windows.count == 1 else { return }
            mac.openWindow("Colors", in: "Shop", at: CGRect(x: 300, y: 300, width: 300, height: 300))
        }
        let kit = WholeTaskKit(mac, model: ScriptedModel { turn, message, write in
            guard turn == 1 else { return write("I see.") }
            desk.goAway()
            write("@do type \(message.id(of: "popup")) \"Other\"\n")
        })
        _ = try await kit.run("Another color")
        XCTAssertTrue(kit.model.messages[1].contains("App: Shop, window \"Colors\""), kit.model.messages[1])
        XCTAssertEqual(mac.frontName, "Pages")
    }
}
