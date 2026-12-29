import CoreGraphics
import XCTest
@testable import WispHands
@testable import WispHandsCore

private struct OnePage: PageReading {
    let note: PageNote
    func read(_ wish: PageWish, of owner: PageOwner, at place: CGPoint?, mayAsk: Bool) -> PageNote { note }
}

/// With the real reader, so with what `ActionContext` holds in the app.
@MainActor
final class PageLookingWholeTests: XCTestCase {
    private func pressed(_ role: String, _ name: String, inDialog: Bool = false, email: String? = nil, address: String? = nil) async throws -> [String] {
        let mac = FakeMac(), pressed = CallNotes()
        let window = mac.addApp("Safari", "com.apple.Safari", window: "Share")
        let page = mac.add("AXWebArea", at: CGRect(x: 0, y: 80, width: 1200, height: 800), in: window)
        var parent = page
        if inDialog {
            parent = mac.add("AXGroup", "Share this album", at: CGRect(x: 50, y: 100, width: 600, height: 500), in: page) { $0.subrole = "AXApplicationDialog" }
            mac.add("AXStaticText", "Who can see this album?", at: CGRect(x: 60, y: 110, width: 300, height: 24), in: parent)
        }
        if let email { _ = mac.add("AXTextField", "Email", at: CGRect(x: 100, y: 200, width: 300, height: 24), in: parent) { $0.value = email } }
        mac.add(role, name, at: CGRect(x: 100, y: 320, width: 200, height: 24), in: parent) { $0.address = address; $0.act = { _ in pressed.all.append(name) } }
        let kind = role == "AXLink" ? "link" : "radio"
        let ids = CallNotes()
        // Turn 2 has no new list, so its number comes from the first message.
        let kit = WholeTaskKit(mac, model: ScriptedModel { turn, message, write in
            if turn == 1 { ids.all.append(message.id(of: "\(kind) \"\(name)\"")) }
            write(turn == 1 ? "@do read page\n" : turn == 2 ? "Moment.\n@do click \(ids.all[0])\n@do done \"There.\"\n" : "No.")
        })
        kit.loop.settings = HandsSettings(askBeforeRisky: false)
        kit.loop.pages = OnePage(note: PageNote(text: "Page: Share\nAddress: https://photos.example/a\n\nWho can see this album?", remarks: []))
        _ = try await kit.loop.run("How long does it take to the airport?", pictures: NoCamera.pictures, page: PageStart("How long does it take to the airport?"))
        return pressed.all
    }

    /// Wisp does not ask what stands around a radio button, so only its name can tell.
    func testARadioButtonIsOnlyAWayToTravel() async throws {
        for (name, inDialog, isRight) in [("Transit", false, true), ("Everyone", false, false), ("Everyone", true, false)] {
            let pressed = try await pressed("AXRadioButton", name, inDialog: inDialog, email: "ann@example.com")
            XCTAssertEqual(pressed, isRight ? [name] : [], "\(name) \(inDialog)")
        }
    }

    /// The page was read, and says nothing about this link.
    func testALinkIsAskedWhereItLeads() async throws {
        for (address, isRight) in [("https://photos.example/logout?continue=https://photos.example/", false), ("https://photos.example/details/3", true)] {
            let pressed = try await pressed("AXLink", "Details", address: address)
            XCTAssertEqual(pressed, isRight ? ["Details"] : [], address)
        }
    }
}
