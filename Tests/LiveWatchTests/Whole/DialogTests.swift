import CoreGraphics
import LiveWatchCore
import WispHandsCore
import XCTest

private enum Dialog {
    static let cancel = CGRect(x: 420, y: 300, width: 130, height: 40)
    static let save = CGRect(x: 640, y: 300, width: 130, height: 40)

    /// It slides in from above in steps, and is only complete after `time`.
    static func slideIn(
        on mac: MadeUpMac, titled title: String, buttons: [(String, CGRect)], within time: Duration
    ) {
        let (place, steps) = (CGRect(x: 380, y: 180, width: 430, height: 190), 6)
        let way = 120.0
        mac.add(MadeUpMac.Thing(
            id: 50, role: "AXSheet", name: title, frame: place.offsetBy(dx: 0, dy: -way), shade: 0.8, parent: 1
        ))
        for (index, button) in buttons.enumerated() {
            mac.add(MadeUpMac.Thing(
                id: 51 + index, name: button.0, frame: button.1.offsetBy(dx: 0, dy: -way), parent: 50, act: { $0.remove(50) }
            ))
        }
        for step in 1...steps { mac.after(time / steps * step) { $0.move(50, down: way / Double(steps)) } }
    }
}

/// Dialogs that are expected, and one that is not.
final class DialogTests: WatchedTaskCase {
    /// The app is slow to show it, it slides, and accessibility reports nothing. A connection that remembers gets only that part of the
    /// screen, once there was a live picture of all of it, and Claude answers with a pixel of it.
    func testADialogIsSeenOnceItStandsStillAndClickedInItsPicture() async throws {
        for memory in [PictureMemory.forgotten, .kept] { try await answerTheDialog(memory) }
    }

    private func answerTheDialog(_ memory: PictureMemory) async throws {
        let mac = mac()
        let reset = CGRect(x: 120, y: 100, width: 200, height: 40)
        mac.add(MadeUpMac.Thing(id: 2, name: "Reset", frame: reset, parent: 1) { mac in
            mac.after(.milliseconds(110)) { mac in
                Dialog.slideIn(
                    on: mac, titled: "Start again?", buttons: [("Cancel", Dialog.cancel)], within: .milliseconds(250)
                )
            }
        })
        let claude = MadeUpClaude(clock: clock) { turn in
            switch turn.number {
            case 1: break  // only the step that does nothing
            case 2: turn.write("@do click \(turn.id(of: "button \"Reset\""))\n")
            default: turn.write("@do click \(try turn.pixel(of: Dialog.cancel))\n@do done \"I left it.\"\n")
            }
        }
        let outcome = try await run(claude, on: mac, memory: memory)
        XCTAssertEqual(outcome, .done("I left it."))
        XCTAssertEqual(mac.clicked, ["Reset", "Cancel"])
        XCTAssertEqual(claude.turns.map(\.pictures.count), [1, 1, 1])
        XCTAssertEqual(claude.turns[1].pictures[0].screen, Self.main.numbered(1), "the first live picture is a whole one")
        let picture = claude.turns[2].pictures[0].screen
        if memory == .kept {
            XCTAssertEqual(picture.number, 2, "a part, under a number of its own")
            XCTAssertLessThan(picture.pixelWidth * picture.pixelHeight, Self.main.bounds.area / 2)
        } else {
            XCTAssertEqual(picture, Self.main.numbered(1))
        }
        XCTAssertTrue(claude.turns[2].message.contains("button \"Cancel\""))
    }

    /// It comes up while Claude writes, and its button lies where Claude points.
    func testAnUnexpectedDialogIsNotClickedByMistake() async throws {
        let mac = mac()
        mac.add(MadeUpMac.Thing(id: 2, name: "Save", frame: Dialog.save, parent: 1))
        let claude = MadeUpClaude(clock: clock) { turn in
            switch turn.number {
            case 1:
                let target = try turn.pixel(of: Dialog.save)
                mac.after(.milliseconds(200)) { mac in
                    Dialog.slideIn(
                        on: mac, titled: "An update is ready", buttons: [("Later", Dialog.cancel), ("Restart", Dialog.save)],
                        within: .milliseconds(150)
                    )
                }
                try await turn.pause(.milliseconds(600))
                turn.write("@do click \(target)\n@do done \"Saved.\"\n")
            case 2:
                XCTAssertTrue(turn.message.contains("no longer there"), turn.message)
                try WatchedTaskCase.assertClaudeSees(mac, turn.claude)
                turn.write("@do click \(turn.id(of: "button \"Later\""))\n@do click \(try turn.pixel(of: Dialog.save))\n")
            default: turn.write("@do click \(turn.id(of: "button \"Save\""))\n@do done \"Saved.\"\n")
            }
        }
        let outcome = try await run(claude, on: mac)
        XCTAssertEqual(outcome, .done("Saved."))
        XCTAssertEqual(mac.clicked.filter { $0 == "Restart" }, [], "\(mac.clicked)")
        XCTAssertEqual(mac.clicked.first, "Later")
        XCTAssertEqual(mac.clicked.last, "Save")
    }
}
