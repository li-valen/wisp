import CoreGraphics
import WispHandsCore
import XCTest
@testable import WispHands

/// A look, and then steps that somebody outside of Wisp has written for it, with the real reader and hands on a made-up Mac.
@MainActor
final class OwnTaskOnMacTests: XCTestCase {
    private let mac = FakeMac()
    private let stage = MacStage()
    private let watcher = MacWatcher()
    private let pressed = CallNotes()
    private lazy var reader = ElementReader(desktop: mac)
    private lazy var own: OwnSteps = {
        let reader = reader
        return OwnSteps(tools: HandsTools(
            listing: reader, hands: MacHands(
                desktop: mac, node: { [reader] in await reader.node(for: $0) }, apps: mac, fronts: mac.fronts, lender: mac.lender, waking: mac, pauseInputMethod: { nil }
            ),
            settling: ScreenSettler(events: MacEvents(mac: mac)), watcher: watcher, poster: mac, person: mac.person
        ), stage: stage, isTask: true)
    }()
    private var place: FrontApp?

    private func button(_ title: String, in window: MacNode, at y: Double) {
        mac.add("AXButton", title, at: CGRect(x: 120, y: y, width: 80, height: 24), in: window) { [pressed] in $0.act = { _ in pressed.all.append(title) } }
    }

    private func look(in place: FrontApp? = nil) async throws -> ScreenLook {
        ScreenLook(pictures: NoCamera.pictures, screens: [FakeMac.screen], list: try await reader.list(in: place)).withoutPictures
    }

    private func id(of name: String, in look: ScreenLook) throws -> ElementID {
        try XCTUnwrap(look.list.elements.first { $0.name == name }?.id, "\(name) in \(look.controls ?? "nothing")")
    }

    private func run(_ lines: [String], seen: ScreenLook?) async throws -> HandsOutcome {
        let steps = try HandLine.steps(in: lines)
        return try await own.run(on: seen?.screens ?? [], seen: seen, asksBeforeRisky: true, onStep: { [weak self] in self?.place = $0 }) { _ in steps }
    }

    func testAnIdOfTheLookIsPressed() async throws {
        let mail = mac.addApp("Mail", "com.apple.mail", window: "Inbox")
        button("Open", in: mail, at: 60)
        button("Archive", in: mail, at: 100)
        let look = try await look()
        let end = try await run(["click \(try id(of: "Archive", in: look))"], seen: look)
        XCTAssertEqual(end, .done(""))
        XCTAssertEqual(pressed.all, ["Archive"])
    }

    /// The numbers go on where the steps have led to, and the next look is about that window, also while the person is back in the terminal.
    func testTheNextLookIsWhereTheStepsHaveLedTo() async throws {
        let notes = mac.addApp("Notes", "com.apple.Notes", window: "Groceries")
        button("New Note", in: notes, at: 60)
        mac.addApp("Terminal", "com.apple.Terminal", window: "claude")
        mac.personGoes(to: "Terminal")
        let first = try await look()
        XCTAssertEqual(first.list.app?.name, "Terminal")
        let end = try await run(["focus \"Notes\""], seen: first)
        XCTAssertEqual(end, .done(""))
        XCTAssertEqual(place?.name, "Notes")
        mac.personGoes(to: "Terminal")
        let second = try await look(in: place)
        XCTAssertEqual(second.list.app?.name, "Notes")
        let next = try await run(["click \(try id(of: "New Note", in: second))"], seen: second)
        XCTAssertEqual(next, .done(""))
        XCTAssertEqual(pressed.all, ["New Note"])
        XCTAssertEqual(mac.frontName, "Terminal", "The person keeps the front")
        let third = try await look()
        XCTAssertEqual(third.list.app?.name, "Terminal", "A look by itself is about what is in front")
    }

    /// Between two looks of somebody else nothing may be left of the first one.
    func testAButtonThatWasReplacedIsGone() async throws {
        let mail = mac.addApp("Mail", "com.apple.mail", window: "Inbox")
        button("Archive", in: mail, at: 100)
        let look = try await look()
        let archive = try id(of: "Archive", in: look)
        for id in mac.items.filter({ $0.value.title == "Archive" }).keys { mac.remove(id) }
        button("Delete", in: mail, at: 100)
        do {
            _ = try await run(["click \(archive)"], seen: look)
            XCTFail("It is another button")
        } catch { XCTAssertEqual(error as? HandsFailure, .gone) }
        XCTAssertEqual(pressed.all, [])
    }

    func testAnotherChatThanTheOneThatWasSeen() async throws {
        let chat = mac.addApp("Messages", "com.apple.MobileSMS", window: "Anna")
        mac.putFocus(on: mac.add("AXTextArea", "Message", at: CGRect(x: 100, y: 400, width: 400, height: 40), in: chat))
        let look = try await look()
        mac.change(chat) { $0.title = "Boss" }
        do {
            _ = try await run(["type \"I hate my boss\""], seen: look)
            XCTFail("That was meant for Anna")
        } catch { XCTAssertEqual(error as? HandsFailure, .gone) }
        XCTAssertEqual(mac.posted, [])
    }

    func testSendingAsks() async throws {
        let mail = mac.addApp("Mail", "com.apple.mail", window: "To Anna")
        button("Send", in: mail, at: 60)
        var questions: [String] = []
        stage.onConfirm = {
            questions += [$0.text]
            return false
        }
        let look = try await look()
        let end = try await run(["click \(try id(of: "Send", in: look)) safe"], seen: look)
        XCTAssertEqual(end, .stopped(.declined))
        XCTAssertEqual(questions, ["“Send” in Mail (To Anna) sends this. Go ahead?"], "Whatever the line says about it")
        XCTAssertEqual(pressed.all, [])
    }

    // MARK: - Beside the person

    private func failure(_ lines: [String], seen: ScreenLook?) async throws -> HandsFailure? {
        do {
            _ = try await run(lines, seen: seen)
            return nil
        } catch let failure as HandsFailure { return failure }
    }

    /// The person reads on in their terminal, and only lends the front for the moment of a click.
    func testAPixelBehindIsClickedInAMomentOfTheirFront() async throws {
        let mail = mac.addApp("Mail", "com.apple.mail", window: "Inbox")
        mac.add("AXImage", "Chart", at: CGRect(x: 300, y: 300, width: 200, height: 100), in: mail) { [pressed] in $0.act = { _ in pressed.all.append("Chart") } }
        mac.addApp("Terminal", "com.apple.Terminal", window: "claude")
        let look = try await look()
        mac.personGoes(to: "Terminal")
        mac.personRests()
        let end = try await run(["click 340 340 safe"], seen: look)
        XCTAssertEqual(end, .done(""))
        XCTAssertEqual(pressed.all, ["Chart"])
        XCTAssertEqual(mac.frontName, "Terminal")
        XCTAssertEqual(mac.loans.first, "hold", "Their keys were held for that moment")
        XCTAssertTrue(mac.loans.contains("let go"))
    }

    /// The steps were written for what stood there before.
    func testAWindowThatThePersonHasUsedSinceIsLookedAtAnew() async throws {
        let mail = mac.addApp("Mail", "com.apple.mail", window: "Inbox")
        let text = mac.add("AXTextArea", "Message", at: CGRect(x: 100, y: 200, width: 600, height: 400), in: mail)
        mac.putFocus(on: text)
        let look = try await look()
        mac.personTypes("Dear Ann")
        let begin = ContinuousClock.now
        let first = try await failure(["type \"Milk\""], seen: look)
        XCTAssertEqual(first, .usedByThem)
        XCTAssertGreaterThan(begin.duration(to: .now), .milliseconds(900), "It has waited until they paused")
        XCTAssertEqual(stage.waits.count, 0, "Nobody has to be told of one second")
        let next = try await run(["type \", hello\""], seen: try await self.look())
        XCTAssertEqual(next, .done(""))
        XCTAssertEqual(mac.value(text), "Dear Ann, hello")
    }

    /// The page may take a while, and the next step would hit what was there before.
    func testNothingIsTypedIntoAPageThatIsNotThereYet() async throws {
        let text = mac.add("AXTextArea", "Address", at: CGRect(x: 100, y: 200, width: 600, height: 40), in: mac.addApp("Safari", "com.apple.Safari", window: "News"))
        mac.putFocus(on: text)
        let trouble = try await failure(["open \"https://example.com\"", "type \"Milk\""], seen: nil)
        XCTAssertEqual(trouble, .notThereYet)
        XCTAssertEqual(mac.value(text), "")
        XCTAssertEqual(mac.links.count, 1)
    }
}
