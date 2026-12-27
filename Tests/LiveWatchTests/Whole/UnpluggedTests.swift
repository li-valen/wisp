import CoreGraphics
import LiveWatchCore
import LiveWatchFakes
import WispHandsCore
import XCTest

/// Two displays, and one of them is unplugged in the middle of a task.
final class UnpluggedTests: WatchedTaskCase {
    private nonisolated static let button = CGRect(x: 100, y: 100, width: 200, height: 40)

    /// A window with a button on `display`. Each click on it counts up in its name.
    private func counter(on display: LiveDisplay) -> MadeUpMac {
        let corner = display.frame.origin
        let mac = mac([Self.main, Self.side], window: CGRect(x: corner.x + 60, y: corner.y + 40, width: 900, height: 500))
        let place = Self.button.offsetBy(dx: corner.x, dy: corner.y)
        mac.add(MadeUpMac.Thing(id: 2, name: "Next", frame: place, parent: 1) { mac in
            mac.change(2) { $0.name = "Next, now \(mac.clicks.count)" }
        })
        return mac
    }

    private func place(of mac: MadeUpMac) throws -> CGRect { try XCTUnwrap(mac.thing(2)).frame }

    func testATaskOnTheOtherDisplayGoesOn() async throws {
        let mac = counter(on: Self.main)
        let place = try place(of: mac)
        let claude = MadeUpClaude(clock: clock) { turn in
            if turn.number == 1 { mac.after(.milliseconds(100)) { $0.connect([WatchedTaskCase.main]) } }
            try await turn.pause(.milliseconds(600))
            turn.write("@do click \(try turn.pixel(of: place))\n" + (turn.number < 3 ? "" : "@do done \"Done.\"\n"))
        }
        let outcome = try await run(claude, on: mac)
        XCTAssertEqual(outcome, .done("Done."))
        XCTAssertEqual(mac.clicks.map(\.id), [2, 2, 2])
        XCTAssertEqual(claude.turns[0].pictures.map(\.screen.number), [1, 2])
        XCTAssertEqual(claude.turns.dropFirst().map { $0.pictures.map(\.screen) }, [[Self.main.numbered(1)], [Self.main.numbered(1)]])
        XCTAssertEqual(troubles, [], "the live view goes on")
    }

    /// Its places are off the desktop now, and macOS would click the nearest edge. The window is on the other display.
    func testATaskOnTheDisplayThatIsGoneGoesOnWhereItsWindowIsNow() async throws {
        let mac = counter(on: Self.side)
        let place = try place(of: mac)
        let claude = MadeUpClaude(clock: clock) { turn in
            guard turn.number == 1 else {
                XCTAssertTrue(turn.message.contains("no longer there"), turn.message)
                try WatchedTaskCase.assertClaudeSees(mac, turn.claude)
                return turn.write("@do click \(try turn.pixel(of: try XCTUnwrap(mac.thing(2)).frame))\n@do done \"Done.\"\n")
            }
            let target = try turn.pixel(of: place)
            XCTAssertTrue(target.hasSuffix("s2"), target)
            mac.after(.milliseconds(100)) { mac in
                mac.move(1, right: 1400, down: 0)
                mac.connect([WatchedTaskCase.main])
            }
            try await turn.pause(.milliseconds(600))
            turn.write("@do click \(target)\n@do click \(target)\n")
        }
        let outcome = try await run(claude, on: mac)
        XCTAssertEqual(outcome, .done("Done."))
        XCTAssertEqual(mac.clicks.map(\.id), [2], "once, and only where it is now")
    }

    func testWithoutAnyDisplayTheTaskEnds() async throws {
        let mac = mac()
        mac.add(MadeUpMac.Thing(id: 2, name: "Next", frame: Self.button, parent: 1))
        let claude = MadeUpClaude(clock: clock) { turn in
            let target = try turn.pixel(of: UnpluggedTests.button)
            mac.after(.milliseconds(100)) { $0.connect([]) }
            try await turn.pause(.milliseconds(600))
            turn.write("@do click \(target)\n")
        }
        do {
            _ = try await run(claude, on: mac)
            XCTFail("there is nothing left to look at")
        } catch {
            XCTAssertTrue(error is MadeUpCamera.NoDisplay, "the camera has the last word: \(error)")
        }
    }

    /// The display with the menu bar is gone, so macOS counts all places from another corner. The numbers Claude knows go on.
    func testATaskGoesOnWhenItsDisplayBecomesTheMainOne() async throws {
        let mac = counter(on: Self.side)
        let place = try place(of: mac)
        let alone = LiveDisplay(id: 2, pixelWidth: 640, pixelHeight: 400, frame: CGRect(x: 0, y: 0, width: 1280, height: 800))
        let claude = MadeUpClaude(clock: clock) { turn in
            guard turn.number == 1 else {
                XCTAssertEqual(turn.pictures.map(\.screen), [alone.numbered(2)])
                return turn.write("@do click \(turn.id(of: "button \"Next\""))\n@do done \"Done.\"\n")
            }
            let target = try turn.pixel(of: place)
            mac.after(.milliseconds(100)) { mac in
                mac.move(1, right: -WatchedTaskCase.side.frame.minX, down: -WatchedTaskCase.side.frame.minY)
                mac.connect([alone])
            }
            try await turn.pause(.milliseconds(600))
            turn.write("@do click \(target)\n")
        }
        let outcome = try await run(claude, on: mac)
        XCTAssertEqual(outcome, .done("Done."))
        XCTAssertEqual(mac.clicks.map(\.id), [2])
        XCTAssertTrue(claude.turns[1].message.contains("no longer there"), claude.turns[1].message)
    }
}
