import CoreGraphics
import WispHandsCore
import XCTest
@testable import WispHands

/// Whole tasks that open a page in the very browser in which the person is writing.
@MainActor
final class WholeTaskLinkTests: XCTestCase {
    private struct Desk {
        let mac = FakeMac(), pressed = CallNotes()
        let mail, text: MacNode

        /// Safari with a mail that they write.
        init(opensWindows: Bool = true) {
            let new = OwnWindow.newWindow
            mail = mac.addApp("Safari", "com.apple.Safari", window: "New Message", shortcuts: opensWindows ? [new: { $0.openWindow("Start Page", in: "Safari") }] : [:])
            text = mac.add("AXTextArea", "Message", at: CGRect(x: 100, y: 100, width: 800, height: 600), in: mail)
            mac.putFocus(on: text)
        }

        @MainActor
        func kit(limits: HandsLimits = .standard, _ script: @escaping ScriptedModel.Script) -> WholeTaskKit {
            let launcher = mac.launcher(for: "Safari") { [pressed] mac, window in
                mac.change(window) { $0.title = "Trains" }
                mac.add("AXButton", "Search", at: CGRect(x: 300, y: 40, width: 90, height: 24), in: window) { $0.act = { _ in pressed.all.append("searched") } }
                if mac.holding != nil { mac.personTypes(" Ann") }
            }
            return WholeTaskKit(mac, limits: limits, apps: launcher, model: ScriptedModel(script))
        }
    }

    private static func app(in message: String) -> String {
        message.split(separator: "\n").first { $0.hasPrefix("App: ") }.map { String($0.dropFirst(5)) } ?? "none"
    }

    func testAPageOpensInAWindowOfItsOwnBehindTheOneTheyWriteIn() async throws {
        let desk = Desk(), mac = desk.mac
        let kit = desk.kit { turn, message, write in
            switch turn {
            case 1:
                mac.personTypes("Dear")
                write("@do open \"https://example.com/trains\"\n")
            case 2: write("@do click \(message.id(of: "button \"Search\""))\n")
            default: write("There are two trains.")
            }
        }
        let outcome = try await kit.run("When does my train leave?")
        XCTAssertEqual(outcome, .answered)
        XCTAssertEqual(kit.model.messages.dropFirst().map(Self.app), Array(repeating: "Safari, window \"Trains\"", count: 2))
        XCTAssertEqual(desk.pressed.all, ["searched"])
        XCTAssertEqual(mac.value(desk.text), "Dear Ann", "what they typed meanwhile as well")
        XCTAssertEqual(mac.item(desk.mail)?.title, "New Message")
        XCTAssertEqual([mac.apps["Safari"]?.window, mac.order.first], [desk.mail.id, desk.mail.id])
        XCTAssertEqual(mac.postedToScreen, [.keyDown(OwnWindow.newWindow), .keyUp(OwnWindow.newWindow)])
    }

    /// They write on while the step waits, in the very window that the task works in until then. To a page that is only opened, that is nothing to look at.
    func testWhatTheyWriteWhileItWaitsIsNoReasonToLookAgain() async throws {
        let desk = Desk(), mac = desk.mac
        let kit = desk.kit { turn, _, write in
            guard turn == 1 else { return write("There it is.") }
            mac.personTypes("Dear")
            for delay in [0.3, 0.6] { DispatchQueue.global().asyncAfter(deadline: .now() + delay) { mac.personTypes(".") } }
            write("@do open \"https://example.com/trains\"\n")
        }
        _ = try await kit.run("When does my train leave?")
        XCTAssertTrue(kit.model.messages[1].hasPrefix("Steps: all done."), kit.model.messages[1])
        XCTAssertEqual(mac.value(desk.text), "Dear.. Ann")
    }

    /// Somebody who only watches wants to see it where they are.
    func testSomebodyWhoWatchesGetsItInTheirWindow() async throws {
        let desk = Desk()
        let kit = desk.kit { turn, _, write in
            write(turn == 1 ? "@do open \"https://example.com/trains\"\n@do done \"Here it is.\"\n" : "?")
        }
        let outcome = try await kit.run("Open the timetable")
        XCTAssertEqual(outcome, .done("Here it is."))
        XCTAssertEqual(desk.mac.item(desk.mail)?.title, "Trains")
        XCTAssertEqual(desk.mac.posted, [])
    }

    func testWithoutANewWindowClaudeIsToldToAsk() async throws {
        let desk = Desk(opensWindows: false), mac = desk.mac
        let kit = desk.kit { turn, _, write in
            guard turn == 1 else { return write("May I open it in your window?") }
            mac.personTypes("Dear")
            write("@do open \"https://example.com/trains\"\n")
        }
        _ = try await kit.run("When does my train leave?")
        XCTAssertTrue(kit.model.messages[1].hasPrefix("Steps: 1 failed (it would open in the window they are using"), kit.model.messages[1])
        XCTAssertEqual(mac.openedLinks, [])
    }

    /// They write on and on, until Wisp gives up. That it is the window of the task as well makes no difference to something that is only opened.
    func testSomebodyWhoDoesNotPauseIsNotDisturbed() async throws {
        let desk = Desk(), mac = desk.mac
        let typing = Task {
            while !Task.isCancelled {
                mac.personTypes("x")
                do { try await Task.sleep(for: .milliseconds(50)) } catch { return }
            }
        }
        defer { typing.cancel() }
        let kit = desk.kit(limits: HandsLimits(patience: .milliseconds(1_500))) { turn, _, write in
            guard turn == 1 else { return write("May I open it in your window?") }
            write("@do open \"https://example.com/trains\"\n")
        }
        kit.stage.onFailure = { typing.cancel() }
        _ = try await kit.run("When does my train leave?")
        XCTAssertTrue(kit.model.messages[1].hasPrefix("Steps: 1 failed (it would open in the window they are using"), kit.model.messages[1])
        XCTAssertEqual(mac.posted, [])
    }
}
