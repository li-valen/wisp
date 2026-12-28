import CoreGraphics
import LiveWatchCore
import WispHandsCore
import XCTest

/// Four things below each other, in a list that can move.
private enum Mail {
    static let rowHeight = 60.0

    static func place(_ row: Int) -> CGRect { CGRect(x: 120, y: 100 + Double(row) * rowHeight, width: 200, height: 40) }

    /// Something comes in on top, and everything makes room: exactly one row, so that another button lies in each place.
    @Sendable static func push(_ mac: MadeUpMac) {
        mac.move(5, down: rowHeight)
        let banner = CGRect(x: 100, y: 80, width: 600, height: 50)
        mac.add(MadeUpMac.Thing(
            id: 6, role: "AXStaticText", name: "Tickets are cheaper today", frame: banner, shade: 0.7, parent: 1
        ))
    }
}

/// Things that move between Claude's look and the click.
final class MovingTargetTests: WatchedTaskCase {
    private func mail() -> MadeUpMac {
        let mac = mac()
        let list = CGRect(x: 100, y: 80, width: 600, height: 400)
        mac.add(MadeUpMac.Thing(id: 5, role: "AXGroup", frame: list, shade: 1, parent: 1))
        for (row, name) in ["Archive", "Reply", "Forward", "Delete"].enumerated() {
            mac.add(MadeUpMac.Thing(id: 10 + row, name: name, frame: Mail.place(row), parent: 5))
        }
        return mac
    }

    /// Claude thinks for a while, and in the middle of it the list moves.
    func testAButtonThatMovesWhileClaudeWritesIsClickedWhereItIsNow() async throws {
        for goesByPixel in [true, false] {
            let mac = mail()
            let claude = MadeUpClaude(clock: clock) { turn in
                let target = goesByPixel ? try turn.pixel(of: Mail.place(1)) : turn.id(of: "button \"Reply\"")
                mac.after(.milliseconds(400), Mail.push)
                turn.write("One moment.\n@do click \(target)")
                try await turn.pause(.milliseconds(700))
                turn.write("\n@do done \"Done.\"\n")
            }
            let outcome = try await run(claude, on: mac)
            XCTAssertEqual(outcome, .done("Done."))
            XCTAssertEqual(mac.clicked, ["Reply"], goesByPixel ? "by pixel" : "by number")
        }
    }

    /// The loop aims once more when the companion has landed.
    func testAButtonThatMovesWhileTheCompanionFliesIsClickedWhereItIsNow() async throws {
        let mac = mail()
        stage.onFlight = { _ in
            Mail.push(mac)
            // The next picture shows it. Not a sleep on the made-up clock: a flight has 160 ms of real time.
            do { try mac.tick() } catch { XCTFail("\(error)") }
        }
        let claude = MadeUpClaude(clock: clock) { turn in
            turn.write("@do click \(try turn.pixel(of: Mail.place(1)))\n@do done \"Done.\"\n")
        }
        try await run(claude, on: mac)
        XCTAssertEqual(mac.clicked, ["Reply"])
    }

    /// Two buttons look the same. Only what is beside them tells which one Claude meant.
    func testOfTwoEqualButtonsTheOneThatWasMeantIsClicked() async throws {
        let mac = mac()
        let list = CGRect(x: 100, y: 80, width: 700, height: 400)
        mac.add(MadeUpMac.Thing(id: 5, role: "AXGroup", frame: list, shade: 1, parent: 1))
        for (row, name) in ["Rent for May", "Trip to Rome", "New bicycle", "Dentist"].enumerated() {
            let place = Mail.place(row)
            mac.add(MadeUpMac.Thing(id: 20 + row, role: "AXStaticText", name: name, frame: place, shade: 1, parent: 5))
            mac.add(MadeUpMac.Thing(id: 30 + row, name: "Open", frame: place.offsetBy(dx: 240, dy: 0), parent: 5))
        }
        let claude = MadeUpClaude(clock: clock) { turn in
            mac.after(.milliseconds(200), Mail.push)
            let place = Mail.place(1).offsetBy(dx: 240, dy: 0)
            let target = try turn.pixel(of: place)
            try await turn.pause(.milliseconds(500))
            turn.write("@do click \(target)\n@do done \"Done.\"\n")
        }
        try await run(claude, on: mac)
        XCTAssertEqual(mac.clicks.map(\.id), [31], "the one of the trip to Rome")
    }
}
