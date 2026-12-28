import CoreGraphics
import WispHandsCore
import XCTest
@testable import WispHands

/// Steps in a page of Chrome that the person has left. There a press answers "ok" and does nothing, but clicks that are sent to the app arrive.
/// All of it was seen in a real Chrome; here it is only made up again.
@MainActor
final class ChromiumBehindTests: XCTestCase {
    private nonisolated static func row(_ y: Double) -> CGRect { CGRect(x: 100, y: y, width: 300, height: 24) }
    private func row(_ y: Double) -> CGRect { Self.row(y) }

    private struct Desk {
        let mac = FakeMac()
        let window, page, letter: MacNode

        init() {
            window = mac.addApp("Google Chrome", "com.google.Chrome", window: "Shop", isChromium: true)
            page = mac.add("AXWebArea", at: CGRect(x: 0, y: 80, width: 1200, height: 800), in: window)
            letter = mac.add("AXTextArea", "Letter", at: CGRect(x: 100, y: 100, width: 800, height: 600), in: mac.addApp("Pages", "com.apple.iWork.Pages", window: "Letter"))
            mac.putFocus(on: letter)
        }
    }

    /// Claude writes this once the person is in Pages. Returns what the next turn says about the steps.
    private func steps(_ desk: Desk, _ write: @escaping @Sendable (String) -> String) async throws -> String {
        let kit = WholeTaskKit(desk.mac, model: ScriptedModel { turn, message, out in
            guard turn == 1 else { return out("I see.") }
            desk.mac.personGoes(to: "Pages")
            out(write(message))
        })
        _ = try await kit.run("Do it")
        XCTAssertEqual(desk.mac.postedToScreen, [])
        XCTAssertEqual(desk.mac.frontName, "Pages")
        XCTAssertEqual(desk.mac.value(desk.letter), "")
        XCTAssertEqual(desk.mac.awake, [], "nothing is kept awake once the task is over")
        return kit.model.messages.last?.split(separator: "\n").first.map(String.init) ?? ""
    }

    func testAButtonInAPageIsClickedAndNotPressed() async throws {
        let desk = Desk(), bought = CallNotes()
        desk.mac.add("AXButton", "Add to cart", at: row(200), in: desk.page) { $0.act = { _ in bought.all.append("one") } }
        desk.mac.add("AXGroup", at: row(240), in: desk.page) { $0.act = { _ in bought.all.append("box") } }
        let result = try await steps(desk) { "@do click \($0.id(of: "button \"Add"))\n@do click 200 250 safe\n" }
        XCTAssertEqual(result, "Steps: all done.")
        XCTAssertEqual(bought.all, ["one", "box"])
        XCTAssertEqual(desk.mac.posted.count, 4, "down and up for each, and nothing moves the pointer")
    }

    func testAButtonOutsideOfThePageIsPressed() async throws {
        let desk = Desk(), reloaded = CallNotes()
        desk.mac.add("AXLink", "News", at: row(200), in: desk.page)
        desk.mac.add("AXButton", "Reload", at: row(20), in: desk.window) { $0.act = { _ in reloaded.all.append("one") } }
        let result = try await steps(desk) { "@do click \($0.id(of: "button \"Reload\""))\n" }
        XCTAssertEqual([result, "\(reloaded.all.count)"], ["Steps: all done.", "1"])
        XCTAssertEqual(desk.mac.posted, [])
    }

    /// A dialog of the page would get the click.
    func testWhatLiesOverAButtonInThePageIsNotClicked() async throws {
        let desk = Desk()
        desk.mac.add("AXButton", "Add to cart", at: row(200), in: desk.page) { $0.act = { _ in XCTFail("clicked") } }
        let result = try await steps(desk) { message in
            desk.mac.add("AXGroup", "Cookies", at: Self.row(200), in: desk.page) { $0.act = { _ in XCTFail("clicked") } }
            return "@do click \(message.id(of: "button \"Add"))\n"
        }
        XCTAssertEqual(result, "Steps: 1 failed (something is in front of it).")
    }

    /// The person has scrolled the page since the list was made.
    func testWhatIsOutOfSightIsScrolledTo() async throws {
        let desk = Desk(), bought = CallNotes()
        let button = desk.mac.add("AXButton", "Add to cart", at: row(200), in: desk.page) { $0.act = { _ in bought.all.append("one") } }
        let result = try await steps(desk) { message in
            desk.mac.scroll(desk.page, by: 2_000)
            return "@do click \(message.id(of: "button \"Add"))\n"
        }
        XCTAssertEqual(result, "Steps: all done.")
        XCTAssertEqual(bought.all, ["one"])
        XCTAssertEqual(desk.mac.item(button)?.frame?.midY, 480, "the middle of the page")
    }

    /// Its window was used and left, so it has no keys: a click into the field gives it those, without changing the order of the windows.
    func testAFieldIsClickedForItsKeysAndGetsSingleLetters() async throws {
        let desk = Desk(), mac = desk.mac
        let field = mac.add("AXTextField", "Name", at: row(200), in: desk.page)
        let result = try await steps(desk) { message in
            // Another window of Chrome that nobody uses any more.
            mac.openWindow("Mail", in: "Google Chrome")
            return "@do type \(message.id(of: "field")) \"Ann\"\n"
        }
        XCTAssertEqual(result, "Steps: all done.")
        XCTAssertEqual(mac.value(field), "Ann")
        XCTAssertEqual(mac.posted.first, .buttonDown(.left, at: CGPoint(x: 250, y: 212)))
        let targets = mac.lock.withLock { mac.events.map(\.target) }
        XCTAssertTrue(targets.allSatisfy { if case let .process(app) = $0 { return app.takesSingleLetters } else { return false } })
    }

    /// A page that sleeps does nothing with the wheel, and what it says about itself is old.
    func testThePageIsAwakeBeforeItIsScrolledAndReadAgain() async throws {
        let desk = Desk()
        let result = try await steps(desk) { _ in "@do scroll down 3\n" }
        XCTAssertEqual(result, "Steps: all done.")
        XCTAssertEqual(desk.mac.scrolled, ["Google Chrome": 300])
        XCTAssertGreaterThanOrEqual(desk.mac.refreshes, 2, "before the step and before the next look")
    }

    func testAPopUpInAPageIsNotOpened() async throws {
        let desk = Desk()
        desk.mac.add("AXPopUpButton", "Country", at: row(200), in: desk.page) { $0.act = { _ in XCTFail("its menu brings the window up") } }
        let result = try await steps(desk) { "@do click \($0.id(of: "popup"))\n" }
        XCTAssertTrue(result.hasPrefix("Steps: 1 failed (its menu would take their keyboard"), result)
    }

    /// A click would take the keys from the window that they are using, so it waits for a pause and is done in front.
    func testNothingIsClickedWhileTheyUseAnotherWindowOfTheBrowser() async throws {
        let mac = FakeMac(), clicked = CallNotes()
        let window = mac.addApp("Google Chrome", "com.google.Chrome", window: "Shop", isChromium: true)
        let page = mac.add("AXWebArea", at: CGRect(x: 0, y: 80, width: 1200, height: 800), in: window)
        mac.add("AXButton", "Add to cart", at: row(200), in: page) { $0.act = { clicked.all.append("from \($0.frontName ?? "")") } }
        let theirs = mac.openWindow("Mail", in: "Google Chrome")
        mac.personClicks(window)
        let kit = WholeTaskKit(mac, model: ScriptedModel { turn, message, write in
            guard turn == 1 else { return write("I see.") }
            mac.personClicks(theirs)
            write("@do click \(message.id(of: "button"))\n")
        })
        _ = try await kit.run("Buy it")
        XCTAssertEqual(clicked.all, ["from Google Chrome"])
        XCTAssertEqual(mac.posted, mac.postedToScreen, "nothing was sent to the browser while they used it")
        XCTAssertTrue(kit.model.messages[1].hasPrefix("Steps: all done."), kit.model.messages[1])
        XCTAssertEqual(mac.apps["Google Chrome"]?.window, theirs.id, "their window has the keys again")
    }
}
