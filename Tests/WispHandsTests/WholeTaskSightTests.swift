import CoreGraphics
import WispHandsCore
import XCTest
@testable import WispHands

/// What Claude gets to see while the person has something else in front, when things are not as they should be: an app that hangs, somebody who leaves in
/// the middle of a look, a page that changes meanwhile. Nothing of what the person has on the screen may be in it.
@MainActor
final class WholeTaskSightTests: XCTestCase {
    private let area = CGRect(x: 100, y: 100, width: 800, height: 600)
    private let button = CGRect(x: 100, y: 20, width: 120, height: 24)

    /// Word with a button in front, and a private letter in Pages.
    private struct Desk {
        let mac = FakeMac()
        let word, letter: MacNode

        init(_ area: CGRect, _ button: CGRect) {
            word = mac.addApp("Word", "com.microsoft.Word", window: "Report")
            mac.add("AXButton", "Save", at: button, in: word) { $0.act = { _ in } }
            letter = mac.add("AXTextArea", "Letter", at: area, in: mac.addApp("Pages", "com.apple.iWork.Pages", window: "Private letter"))
            mac.putFocus(on: letter)
        }
    }

    // MARK: - An app that hangs behind

    /// Word is busy with saving, and they have gone on.
    func testAnAppThatHangsBehindShowsNothingOfTheScreen() async throws {
        let desk = Desk(area, button), mac = desk.mac
        let kit = WholeTaskKit(mac, model: ScriptedModel { turn, message, write in
            guard turn == 1 else { return write("It is saving.") }
            mac.personGoes(to: "Pages")
            mac.reacts { $0.quirks.hangsBehind = true }
            write("@do click \(message.id(of: "button \"Save\""))\n")
        })
        _ = try await kit.run("Save it")
        XCTAssertTrue(mac.quirks.hangsBehind)
        XCTAssertFalse(kit.model.pictures[1].contains("The only screen"), "\(kit.model.pictures)")
        XCTAssertFalse(kit.model.messages[1].contains("typed or clicked in your window"), kit.model.messages[1])
        XCTAssertFalse(kit.model.messages[1].contains("Letter"), kit.model.messages[1])
    }

    /// Whatever they do in Pages is none of its business.
    func testNobodyIsWaitedForWhoTypesElsewhereWhileTheAppHangs() async throws {
        let desk = Desk(area, button), mac = desk.mac
        let kit = WholeTaskKit(mac, limits: HandsLimits(patience: .seconds(3)), model: ScriptedModel { turn, message, write in
            guard turn == 1 else { return write("It is saving.") }
            mac.personGoes(to: "Pages")
            mac.reacts { mac in if mac.frontName == "Pages", mac.value(desk.letter).isEmpty { mac.quirks.hangsBehind = true } }
            write("@do click \(message.id(of: "button \"Save\""))\n")
        })
        let typing = Task {
            while !Task.isCancelled {
                if mac.quirks.hangsBehind { mac.personTypes("x") }
                do { try await Task.sleep(for: .milliseconds(100)) } catch { return }
            }
        }
        defer { typing.cancel() }
        let outcome = try await kit.run("Save it")
        XCTAssertEqual(outcome, .answered)
        XCTAssertEqual(kit.stage.waits, [])
    }

    // MARK: - In the middle of a look

    /// They press cmd+tab while the picture is taken.
    func testAPictureOfWhatTheyHaveGoneToIsThrownAway() async throws {
        let desk = Desk(area, button), mac = desk.mac
        let camera = MacCamera(mac: mac) { $0.personGoes(to: "Pages") }
        let kit = WholeTaskKit(mac, camera: camera, model: ScriptedModel { turn, message, write in
            write(turn == 1 ? "@do click \(message.id(of: "button \"Save\""))\n" : "It is saved.")
        })
        _ = try await kit.run("Save it")
        XCTAssertEqual(kit.model.pictures[1], ["Window \(desk.word.id)"])
        XCTAssertTrue(kit.model.messages[1].contains("App: Word"), kit.model.messages[1])
    }

    /// A click on a link in Chrome behind their window: title and controls change while the list is made twice.
    func testTitleAndControlsAreOfTheSamePage() async throws {
        let mac = FakeMac(), lists = CallNotes(), button = button
        let shop = mac.addApp("Chrome", "com.google.Chrome", window: "Cart", isChromium: true)
        mac.add("AXButton", "Go", at: button, in: shop) { $0.act = { _ in } }
        mac.addApp("Pages", "com.apple.iWork.Pages", window: "Letter")
        let kit = WholeTaskKit(mac, model: ScriptedModel { turn, message, write in
            switch turn {
            case 1:
                mac.personGoes(to: "Pages")
                mac.onList = { mac in
                    lists.all.append("list")
                    guard lists.all.count == 2 else { return }
                    mac.change(shop) { $0.title = "Checkout" }
                    mac.add("AXButton", "Pay now", at: button.offsetBy(dx: 200, dy: 0), in: shop)
                }
                write("@do scroll down 1\n")
            case 2: write("@do key down\n@do done \"Yes.\"\n")
            default: write("no")
            }
        })
        let outcome = try await kit.run("Go on")
        XCTAssertTrue(kit.model.messages[1].contains("window \"Checkout\""), kit.model.messages[1])
        XCTAssertTrue(kit.model.messages[1].contains("Pay now"), kit.model.messages[1])
        XCTAssertEqual(outcome, .done("Yes."))
    }
}
