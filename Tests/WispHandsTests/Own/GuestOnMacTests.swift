import CoreGraphics
import WispHandsCore
import XCTest
@testable import WispHands

/// Steps and short commands of somebody at the door, with the real reader and hands, while the person writes a letter. They have asked for nothing, and all of
/// their words have to be in the letter.
@MainActor
final class GuestOnMacTests: XCTestCase {
    private let area = CGRect(x: 100, y: 100, width: 800, height: 600)
    private let mac = FakeMac()
    private var note = MacNode(mac: FakeMac(), id: 0), letter = MacNode(mac: FakeMac(), id: 0)

    override func setUp() async throws {
        letter = mac.add("AXTextArea", "Letter", at: area, in: mac.addApp("Pages", "com.apple.iWork.Pages", window: "Letter"))
        note = mac.add("AXTextArea", "Note", at: area, in: mac.addApp("Notes", "com.apple.Notes", window: "Groceries"))
        [note, letter].forEach(mac.putFocus)
    }

    private func write(_ parts: [String]) async throws {
        for part in parts {
            mac.personTypes(part)
            try await Task.sleep(for: .milliseconds(120))
        }
    }

    private func texts() -> [String] { [mac.value(letter), mac.value(note)] }

    func testWhatAGuestOpensStaysBehindHoweverItWasAsked() async throws {
        let kit = WholeTaskKit(mac, model: ScriptedModel { _, _, _ in })
        for (isTask, hasLooked) in [(false, false), (true, false), (true, true)] {
            [letter, note].forEach { mac.change($0) { $0.value = "" } }
            mac.personGoes(to: "Pages")
            let seen = hasLooked ? ScreenLook(pictures: [], screens: [FakeMac.screen], list: try await kit.reader.list(in: nil)) : nil
            let writer = Task { try await write(["Dear ", "Ann, ", "I will ", "see you ", "on Friday"]) }
            try await Task.sleep(for: .milliseconds(280))
            let own = OwnSteps(tools: kit.tools, stage: kit.stage, isTask: isTask)
            _ = try await own.run(on: [FakeMac.screen], seen: seen, asksBeforeRisky: true, isTheirWish: false) { _ in [HandStep(.open("Notes"), isSafe: true)] }
            try await writer.value
            XCTAssertEqual(texts(), ["Dear Ann, I will see you on Friday", ""], "steps \(isTask), after a look \(hasLooked)")
            XCTAssertEqual(mac.frontName, "Pages")
        }
    }

    /// They have touched nothing between the look and the steps, because they think about the next words.
    func testSomebodyWhoThinksDoesNotWaitForWhatAGuestOpens() async throws {
        let kit = WholeTaskKit(mac, model: ScriptedModel { _, _, _ in })
        let own = OwnSteps(tools: kit.tools, stage: kit.stage, isTask: true)
        mac.personTypes("Dear Ann, ")
        try await Task.sleep(for: .milliseconds(100))
        let seen = ScreenLook(pictures: [], screens: [FakeMac.screen], list: try await kit.reader.list(in: nil))
        mac.personRests()
        _ = try await own.run(on: [FakeMac.screen], seen: seen, asksBeforeRisky: true) { _ in [HandStep(.open("Notes")), HandStep(.wait(seconds: 0.1))] }
        _ = try await own.run(on: [FakeMac.screen], seen: seen, asksBeforeRisky: true) { _ in [HandStep(.open("Notes"))] }
        mac.personTypes("see you")
        XCTAssertEqual(texts(), ["Dear Ann, see you", ""])
    }

    func testStepsWithoutALookWaitForSomebodyWhoIsTyping() async throws {
        let kit = WholeTaskKit(mac, model: ScriptedModel { _, _, _ in })
        let own = OwnSteps(tools: kit.tools, stage: kit.stage, isTask: true)
        mac.personTypes("Dear Ann, ")
        do {
            _ = try await own.run(on: [FakeMac.screen], asksBeforeRisky: true) { _ in [HandStep(.type(text: "hello there"))] }
            XCTFail("it came into the letter")
        } catch { XCTAssertEqual(error as? HandsFailure, .usedByThem) }
        XCTAssertEqual(mac.value(letter), "Dear Ann, ")
    }
}
