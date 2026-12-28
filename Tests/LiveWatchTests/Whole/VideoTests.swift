import CoreGraphics
import LiveWatchCore
import WispHandsCore
import XCTest

/// A video that plays right beside what Claude acts on.
final class VideoTests: WatchedTaskCase {
    private let video = CGRect(x: 360, y: 90, width: 600, height: 360)
    private let like = CGRect(x: 120, y: 160, width: 200, height: 40)

    /// The app shows that it got the click after 80 ms, and says nothing about it.
    private func player() -> MadeUpMac {
        let mac = mac()
        mac.add(
            MadeUpMac.Thing(id: 2, role: "AXImage", frame: video, parent: 1, isVideo: true),
            MadeUpMac.Thing(id: 3, name: "Like", frame: like, parent: 1) { mac in
                mac.after(.milliseconds(80)) { $0.change(3) { $0.name = "You like this" } }
            }
        )
        return mac
    }

    private func claude(on mac: MadeUpMac) -> MadeUpClaude {
        MadeUpClaude(clock: clock) { [like] turn in
            guard turn.number > 1 else { return turn.write("@do click \(try turn.pixel(of: like))\n") }
            turn.write("@do done \"Done.\"\n")
        }
    }

    func testItHoldsNobodyUpOnceItHasBeenWatched() async throws {
        let mac = player()
        let claude = claude(on: mac)
        try await run(claude, on: mac, watched: .seconds(4))
        XCTAssertEqual(mac.clicked, ["Like"])
        XCTAssertEqual(claude.turns.count, 2)
        XCTAssertTrue(claude.turns[1].message.contains("You like this"))
        try Self.assertClaudeSees(mac, claude, except: video)
        // Settled after the click and at the end of the turn, whose limits together are more than two seconds.
        let time = mac.clicks[0].at.duration(to: claude.turns[1].at)
        XCTAssertLessThan(time, .milliseconds(500), "the label came after 80")
    }

    /// They scroll through something of their own that lies over the window of the task.
    func testThePersonScrollsElsewhereAndAClickSettlesAsFast() async throws {
        var times: [Bool: Duration] = [:]
        for isBehind in [false, true] {
            let mac = mac()
            mac.add(MadeUpMac.Thing(id: 3, name: "Like", frame: like, parent: 1) { mac in
                mac.after(.milliseconds(80)) {
                    $0.change(3) { $0.name = "You like this" }
                    $0.report()
                }
            })
            let claude = MadeUpClaude(clock: clock) { turn in
                guard turn.number > 1 else {
                    if isBehind { mac.isBehind = true }
                    if isBehind { mac.add(MadeUpMac.Thing(id: 9, role: "AXImage", frame: CGRect(x: 0, y: 0, width: 1200, height: 750), isVideo: true)) }
                    return turn.write("@do click \(turn.id(of: "button \"Like\""))\n")
                }
                turn.write("@do done \"Done.\"\n")
            }
            try await run(claude, on: mac, watched: .milliseconds(500))
            XCTAssertEqual(mac.clicked.count, 1)
            XCTAssertTrue(claude.turns[1].message.contains("You like this"))
            times[isBehind] = mac.clicks[0].at.duration(to: claude.turns[1].at)
        }
        XCTAssertLessThanOrEqual(try XCTUnwrap(times[true]), try XCTUnwrap(times[false]))
    }

    /// Until then nobody can know that it always moves. It costs time, but nothing else.
    func testBeforeThatItCostsNoMoreThanTheLimits() async throws {
        let mac = player()
        let claude = claude(on: mac)
        try await run(claude, on: mac, watched: .milliseconds(500))
        XCTAssertEqual(mac.clicked, ["Like"])
        let time = mac.clicks[0].at.duration(to: claude.turns[1].at)
        let longest = HandsTiming.settle(.endOfTurn).limit + .milliseconds(200)
        XCTAssertLessThan(time, longest)
    }

    /// What is around the button changes in every picture and tells nothing.
    func testAButtonThatMovesBesideItIsNeverMistakenForAnother() async throws {
        let mac = player()
        mac.add(MadeUpMac.Thing(id: 4, name: "Report", frame: like.offsetBy(dx: 0, dy: -60), parent: 1))
        let claude = MadeUpClaude(clock: clock) { [like] turn in
            guard turn.number == 1 else {
                return turn.write("@do click \(turn.id(of: "button \"Like\""))\n@do done \"Done.\"\n")
            }
            let target = try turn.pixel(of: like)
            mac.after(.milliseconds(200)) { mac in for id in [3, 4] { mac.move(id, down: 60) } }
            try await turn.pause(.milliseconds(500))
            turn.write("@do click \(target)\n@do done \"Done.\"\n")
        }
        try await run(claude, on: mac, watched: .seconds(4))
        XCTAssertEqual(mac.clicked, ["Like"])
    }
}
