import CoreGraphics
import WispHandsCore
import XCTest
@testable import WispHands

/// Steps in a web page while its window is on another desktop, or while the person uses the same browser: the page does them itself. Nothing comes forward, and nothing
/// goes through their mouse or keyboard.
@MainActor
final class PageHandsTests: XCTestCase {
    private func row(_ y: Double) -> CGRect { CGRect(x: 100, y: y, width: 300, height: 24) }

    private struct Desk {
        let mac = FakeMac()
        let window, page, letter: MacNode

        init(_ bundle: String = "com.google.Chrome") {
            window = mac.addApp("Browser", bundle, window: "Shop", isChromium: bundle.contains("Chrome"))
            page = mac.add("AXWebArea", at: CGRect(x: 0, y: 80, width: 1200, height: 800), in: window)
            letter = mac.add("AXTextArea", "Letter", at: CGRect(x: 100, y: 100, width: 800, height: 600), in: mac.addApp("Pages", "com.apple.iWork.Pages", window: "Letter"))
            mac.putFocus(on: letter)
            mac.scripts = FakeMac.PageScripts()
        }
    }

    /// Claude writes this once they have swiped to another desktop. Returns what each later turn says about the steps.
    private func steps(
        _ desk: Desk, away: Bool = true, confirm: Bool? = nil, _ write: [@Sendable (String) -> String]
    ) async throws -> [String] {
        let kit = WholeTaskKit(desk.mac, model: ScriptedModel { turn, message, out in
            guard turn <= write.count else { return out("I see.") }
            if turn == 1 {
                desk.mac.personGoes(to: "Pages")
                if away { desk.mac.moveToAnotherDesktop(desk.window) }
            }
            out(write[turn - 1](message))
        })
        if let confirm { kit.stage.onConfirm = { _ in confirm } }
        _ = try await kit.run("Do it")
        XCTAssertEqual(desk.mac.postedToScreen, [])
        XCTAssertEqual(desk.mac.loans, [])
        XCTAssertEqual(desk.mac.value(desk.letter), "")
        return kit.model.messages.dropFirst().map { $0.split(separator: "\n").first.map(String.init) ?? "" }
    }

    func testAFormOnAnotherDesktop() async throws {
        let desk = Desk(), mac = desk.mac, done = CallNotes()
        let name = mac.add("AXTextField", "Name", at: row(200), in: desk.page) { $0.value = "old" }, size = mac.add("AXPopUpButton", "Size", at: row(240), in: desk.page)
        let news = mac.add("AXCheckBox", "News", at: row(280), in: desk.page) { $0.value = "0" }
        mac.add("AXButton", "Next", at: row(320), in: desk.page) { $0.act = { mac in done.all.append("next"); mac.change(desk.window) { $0.title = "Shop, page 2" } } }
        let results = try await steps(desk, [{ list in
            """
            @do type \(list.id(of: "field \"Name\"")) "Ann"
            @do type \(list.id(of: "popup")) "Large"
            @do click \(list.id(of: "checkbox"))
            @do click \(list.id(of: "button \"Next\""))

            """
        }])
        XCTAssertEqual(results, ["Steps: all done."])
        XCTAssertEqual([mac.value(name), mac.value(size), mac.value(news)] + done.all, ["Ann", "Large", "1", "next"])
        XCTAssertEqual(mac.posted, [], "nothing was sent to the app either")
    }

    /// Without this it would take a loan, which flashes.
    func testInTheBrowserThatTheyAreUsing() async throws {
        let desk = Desk(), mac = desk.mac, done = CallNotes()
        mac.add("AXButton", "Next", at: row(320), in: desk.page) { $0.act = { mac in done.all.append("next"); mac.change(desk.window) { $0.title = "Shop 2" } } }
        let theirs = mac.openWindow("Their mail", in: "Browser")
        mac.personClicks(desk.window)
        let kit = WholeTaskKit(mac, model: ScriptedModel { turn, list, out in
            guard turn == 1 else { return out("I see.") }
            mac.personClicks(theirs)
            out("@do click \(list.id(of: "button \"Next\""))\n")
        })
        _ = try await kit.run("Go on")
        XCTAssertEqual([done.all, mac.loans], [["next"], []])
        XCTAssertEqual(mac.posted, [])
        XCTAssertEqual(mac.apps["Browser"]?.window, theirs.id)
    }

    func testAPageThatWantsARealClick() async throws {
        let desk = Desk(), next = { @Sendable (list: String) in "@do click \(list.id(of: "button \"Next\""))\n" }
        desk.mac.add("AXButton", "Next", at: row(320), in: desk.page) { $0.wantsRealClick = true; $0.act = { _ in XCTFail("pressed") } }
        let results = try await steps(desk, [next, next])
        XCTAssertTrue(results.first?.contains("shows no change") == true, "\(results)")
        XCTAssertTrue(results.last?.contains("needs its window in front") == true, "\(results)")
        XCTAssertEqual(desk.mac.scripts?.deeds.filter { $0.act == .press(twice: false) }.count, 1, "never a second time by itself")
    }

    func testTheBrowserSaysWhatItNeeds() async throws {
        for (bundle, place) in [("com.google.Chrome", "View > Developer"), ("com.apple.Safari", "Settings > Developer")] {
            let desk = Desk(bundle)
            desk.mac.scripts?.trouble = .settingOff
            desk.mac.add("AXTextField", "Name", at: row(200), in: desk.page)
            let results = try await steps(desk, [{ "@do key cmd+r\n@do type \($0.id(of: "field")) \"Ann\"\n" }])
            XCTAssertEqual(results, ["Steps: 1 failed (tell them to go there, or to turn on \(place) > Allow JavaScript from Apple Events), 2 not run."])
        }
    }

    // MARK: - What stays as it is

    func testARiskyStepIsAskedAbout() async throws {
        for isYes in [true, false] {
            let desk = Desk(), sent = CallNotes()
            desk.mac.add("AXButton", "Send", at: row(320), in: desk.page) { $0.act = { mac in sent.all.append("sent"); mac.change(desk.window) { $0.title = "Sent" } } }
            _ = try await steps(desk, confirm: isYes, [{ "@do click \($0.id(of: "button \"Send\""))\n" }])
            XCTAssertEqual(sent.all, isYes ? ["sent"] : [])
        }
    }

    func testAPasswordStaysTheirs() async throws {
        let desk = Desk()
        let secret = desk.mac.add("AXTextField", "Password", at: row(200), in: desk.page) { $0.subrole = "AXSecureTextField" }
        let results = try await steps(desk, [{ "@do type \($0.id(of: "password")) \"abc\"\n" }])
        XCTAssertEqual(results, ["Steps: 1 failed (password field, only the user types there)."])
        XCTAssertEqual(desk.mac.value(secret), "")
        XCTAssertEqual(desk.mac.scripts?.deeds, [])
    }

    /// The page has a field with the focus as well, but it is the address bar that Claude and the question went by.
    func testAKeyForTheAddressBarIsNotForThePage() async throws {
        let desk = Desk(), bar = desk.mac.add("AXTextField", "Address", at: row(20), in: desk.window)
        desk.mac.add("AXTextField", "Name", at: row(200), in: desk.page)
        desk.mac.putFocus(on: bar)
        _ = try await steps(desk, [{ _ in "@do key down\n" }])
        XCTAssertEqual(desk.mac.scripts?.deeds, [])
    }

    func testARiddleForHumansAndShortcutsAreNotForPages() async throws {
        for step in ["@do click \"I'm not a robot\"\n", "@do key cmd+s\n", "@do menu \"File > Save\"\n"] {
            let desk = Desk()
            desk.mac.addMenu("File", [("Save", "S")]) { _ in XCTFail("saved") }
            desk.mac.add("AXCheckBox", "I'm not a robot", at: row(200), in: desk.page)
            desk.mac.add("AXTextField", "Name", at: row(240), in: desk.page)
            let results = try await steps(desk, [{ list in "@do click \(list.id(of: "field"))\n" + (step.contains("robot") ? "@do click \(list.id(of: "checkbox"))\n" : step) }])
            XCTAssertTrue(results.first?.contains("2 failed") == true, "\(step): \(results)")
            XCTAssertEqual(desk.mac.scripts?.deeds.filter { $0.act != .look }.map(\.name), ["Name"], step)
        }
    }
}
