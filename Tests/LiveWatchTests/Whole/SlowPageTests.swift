import CoreGraphics
import LiveWatchCore
import WispHandsCore
import XCTest

/// A page that takes its time, and says nothing about it through accessibility.
final class SlowPageTests: WatchedTaskCase {
    private let download = CGRect(x: 120, y: 560, width: 200, height: 40)

    /// A link to a page. A wheel turns while the rows come one by one, and at `end` there is a button in its place.
    private func shop(loadingUntil end: Duration) -> MadeUpMac {
        let (mac, download, begin) = (mac(), download, Duration.milliseconds(90))
        let link = CGRect(x: 120, y: 100, width: 200, height: 40)
        mac.add(MadeUpMac.Thing(id: 2, role: "AXLink", name: "Reports", frame: link, parent: 1) { mac in
            mac.after(begin) { mac in
                mac.remove(2)
                let wheel = CGRect(x: 600, y: 300, width: 45, height: 45)
                mac.add(MadeUpMac.Thing(id: 3, role: "AXImage", frame: wheel, parent: 1, isVideo: true))
            }
            for row in 1...5 {
                mac.after(begin + (end - begin) / 6 * row) { mac in
                    let place = CGRect(x: 120, y: 80 + Double(row) * 60, width: 300, height: 40)
                    mac.add(MadeUpMac.Thing(
                        id: 10 + row, role: "AXStaticText", name: "Report number \(row)", frame: place, shade: 1, parent: 1
                    ))
                }
            }
            mac.after(end) { mac in
                mac.remove(3)
                mac.add(MadeUpMac.Thing(id: 4, name: "Download", frame: download, parent: 1))
            }
        })
        return mac
    }

    func testClaudeGetsThePageOnceItIsThere() async throws {
        let (mac, download) = (shop(loadingUntil: .milliseconds(1100)), download)
        let claude = MadeUpClaude(clock: clock) { turn in
            guard turn.number > 1 else { return turn.write("Sure.\n@do click \(turn.id(of: "link \"Reports\""))\n") }
            turn.write("@do click \(try turn.pixel(of: download))\n@do done \"Here it is.\"\n")
        }
        let outcome = try await run(claude, on: mac)
        XCTAssertEqual(outcome, .done("Here it is."))
        XCTAssertEqual(mac.clicked, ["Reports", "Download"])
        XCTAssertEqual(claude.turns.count, 2)
        try Self.assertClaudeSees(mac, claude)
        let time = mac.clicks[0].at.duration(to: claude.turns[1].at)
        XCTAssertGreaterThan(time, .milliseconds(1100))
        XCTAssertLessThan(time, .milliseconds(1400), "and no time is lost once it is there")
    }

    /// The same page, to show what the pictures are good for.
    func testByTheEventsAloneClaudeWouldGetAnEmptyPage() async throws {
        let mac = shop(loadingUntil: .milliseconds(1100))
        let claude = MadeUpClaude(clock: clock) { turn in
            turn.write(turn.number > 1 ? "It is empty." : "@do click \(turn.id(of: "link \"Reports\""))\n")
        }
        let outcome = try await run(claude, on: mac, isSettledByEventsAlone: true)
        XCTAssertEqual(outcome, .answered)
        XCTAssertFalse(try XCTUnwrap(claude.turns.last).message.contains("Download"))
    }

    /// Claude takes its time before it asks to wait. By then the wheel has turned for longer than what counts as moving by
    /// itself, but it has turned because of the click.
    func testAWaitThatComesLateIsStillAboutTheWheel() async throws {
        let (mac, download) = (shop(loadingUntil: .seconds(7)), download)
        let claude = MadeUpClaude(clock: clock) { turn in
            switch turn.number {
            case 1: turn.write("@do click \(turn.id(of: "link \"Reports\""))\n")
            case 2:
                try await turn.pause(.milliseconds(2500))
                turn.write("It is still loading.\n@do wait\n")
            default: turn.write("@do click \(try turn.pixel(of: download))\n@do done \"Here it is.\"\n")
            }
        }
        let outcome = try await run(claude, on: mac)
        XCTAssertEqual(outcome, .done("Here it is."))
        XCTAssertEqual(mac.clicked, ["Reports", "Download"])
        XCTAssertEqual(claude.turns.count, 3)
        let time = mac.clicks[0].at.duration(to: claude.turns[2].at)
        XCTAssertGreaterThan(time, .seconds(7))
        XCTAssertLessThan(time, .milliseconds(7600), "and no time is lost once it is there")
    }

    /// Waiting for ever is no use either. Claude sees the wheel and asks to wait.
    func testAPageSlowerThanTheLimitTakesOneMoreTurn() async throws {
        let (mac, download) = (shop(loadingUntil: .seconds(5)), download)
        let claude = MadeUpClaude(clock: clock) { turn in
            switch turn.number {
            case 1: turn.write("@do click \(turn.id(of: "link \"Reports\""))\n")
            case 2: turn.write("It is still loading.\n@do wait\n")
            default: turn.write("@do click \(try turn.pixel(of: download))\n@do done \"Here it is.\"\n")
            }
        }
        try await run(claude, on: mac)
        XCTAssertEqual(mac.clicked, ["Reports", "Download"])
        XCTAssertEqual(claude.turns.count, 3)
        try Self.assertClaudeSees(mac, claude)
        let limit = HandsTiming.settle(.endOfTurn).limit
        XCTAssertLessThan(claude.turns[0].at.duration(to: claude.turns[1].at), limit + .milliseconds(300))
    }
}
