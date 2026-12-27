import CoreGraphics
import LiveWatchCore
import WispHandsCore
import XCTest

/// The order in which Wisp looks: the camera for the question, then the first step, and only with that the live view.
final class FirstStepsTests: WatchedTaskCase {
    private nonisolated static let next = CGRect(x: 120, y: 160, width: 200, height: 40)
    private nonisolated static let rowHeight = 60.0

    /// Buttons below each other that all can move at once.
    private func page() -> MadeUpMac {
        let mac = mac()
        mac.add(MadeUpMac.Thing(id: 5, role: "AXGroup", frame: CGRect(x: 100, y: 80, width: 600, height: 420), shade: 1, parent: 1))
        for (row, name) in ["Archive", "Next", "Forward", "Delete"].enumerated() {
            let place = Self.next.offsetBy(dx: 0, dy: Double(row - 1) * Self.rowHeight)
            mac.add(MadeUpMac.Thing(id: 10 + row, name: name, frame: place, parent: 5))
        }
        return mac
    }

    /// Everything goes down by one row, so that another button lies in each place.
    @Sendable private nonisolated static func push(_ mac: MadeUpMac) {
        mac.move(5, down: rowHeight)
        let banner = CGRect(x: 100, y: 80, width: 600, height: 50)
        mac.add(MadeUpMac.Thing(id: 6, role: "AXStaticText", name: "Tickets are cheaper today", frame: banner, shade: 0.7, parent: 1))
    }

    /// What macOS was asked to do, without the times.
    private func asked(_ mac: MadeUpMac) -> [String] { mac.capture.log.all.map { $0.components(separatedBy: " at ")[0] } }

    // MARK: - When it begins

    func testAnAnswerWithoutStepsNeverStartsTheStream() async throws {
        let mac = page()
        for answer in ["It is blue.", "It is blue.\n@do done \"It is blue.\"\n", "@do clikc e1\n"] {
            let claude = MadeUpClaude(clock: clock) { turn in
                try await turn.pause(.seconds(3))
                turn.write(turn.number == 1 ? answer : "I cannot do that.")
            }
            try await run(claude, on: mac, watched: nil)
            XCTAssertEqual(asked(mac), [], answer)
            XCTAssertEqual(eyes?.isWatching, false)
        }
        XCTAssertEqual(mac.clicked, [])
    }

    func testTheStreamStartsWithTheFirstStepAndNotBefore() async throws {
        let mac = page()
        let claude = MadeUpClaude(clock: clock) { turn in
            try await turn.pause(.seconds(2))
            XCTAssertEqual(mac.capture.log.all, [], "Claude is still thinking")
            turn.write("One moment.\n@do click \(turn.id(of: "button \"Next\""))")
            try await turn.pause(.seconds(1))
            XCTAssertEqual(mac.capture.log.all, [], "half a step is none")
            turn.write("\n@do done \"Done.\"\n")
        }
        try await run(claude, on: mac, watched: nil)
        XCTAssertEqual(mac.clicked, ["Next"])
        XCTAssertEqual(asked(mac).prefix(1), ["find"])
        XCTAssertEqual(mac.capture.capturing.count, 0)
    }

    /// macOS never gets the stream going. Everything is done as if there were none, and no step waits for it.
    func testNoStepAndNoLookWaitsForTheStream() async throws {
        let mac = page()
        await mac.capture.startGate.close()
        let claude = MadeUpClaude(clock: clock) { turn in
            guard turn.number < 3 else { return turn.write("@do done \"Done.\"\n") }
            turn.write("@do click \(turn.id(of: "button \"Next\""))\n@do click \(try turn.pixel(of: Self.next))\n")
        }
        let begin = clock.now
        let outcome = try await run(claude, on: mac, watched: nil)
        XCTAssertEqual(outcome, .done("Done."))
        XCTAssertEqual(mac.clicked, ["Next", "Next", "Next", "Next"])
        XCTAssertLessThanOrEqual(try XCTUnwrap(mac.clicks.first?.at), begin + WatchTiming.frameInterval, "the first click comes at once")
        // The events alone say when it is quiet: twice after a click and once at the end, in each of two turns.
        XCTAssertLessThan(begin.duration(to: claude.turns[2].at), .seconds(1))
        XCTAssertEqual(claude.turns.map { $0.pictures.map(\.screen) }, Array(repeating: [Self.main.numbered(1)], count: 3))
        await mac.capture.startGate.open()
    }

    // MARK: - Which picture counts

    /// Claude has only the camera's picture of the question, and the page moves once the live view is on. The pointer is in that
    /// picture and not in the live ones.
    func testAPixelOfTheQuestionsPictureIsFollowed() async throws {
        let mac = page()
        let claude = MadeUpClaude(clock: clock) { turn in
            let target = try turn.pixel(of: Self.next)
            mac.after(.milliseconds(200), Self.push)
            try await turn.pause(.milliseconds(600))
            turn.write("@do click \(target)\n@do done \"Done.\"\n")
        }
        try await run(claude, on: mac)
        XCTAssertEqual(mac.clicked, ["Next"])
        XCTAssertEqual(claude.turns.count, 1)
    }

    /// The page moves with the first step, before anything is watched. What Claude sees is still the picture from before that.
    func testAPageThatMovedBeforeTheFirstFrameIsNoticed() async throws {
        let mac = page()
        mac.change(10) { $0.act = Self.push }
        let claude = MadeUpClaude(clock: clock) { turn in
            let target = try turn.pixel(of: Self.next)
            turn.write("@do click \(turn.id(of: "button \"Archive\""))\n")
            try await turn.pause(.milliseconds(900))
            turn.write("@do click \(target)\n@do done \"Done.\"\n")
        }
        try await run(claude, on: mac, watched: nil)
        XCTAssertEqual(mac.clicked, ["Archive", "Next"])
        XCTAssertEqual(claude.turns.count, 1)
    }

    /// The stream takes so long that the camera takes the pictures of the second turn, too. A pixel counts in those from then on, and
    /// not in the ones of the question.
    func testAPixelCountsInTheCamerasLastPictureWhenTheStreamIsLate() async throws {
        let mac = page()
        await mac.capture.startGate.close()
        mac.change(10) { $0.act = Self.push }
        let below = Self.next.offsetBy(dx: 0, dy: Self.rowHeight)
        let claude = MadeUpClaude(clock: clock) { turn in
            guard turn.number == 2 else { return turn.write("@do click \(turn.id(of: "button \"Archive\""))\n") }
            XCTAssertEqual(mac.capture.capturing.count, 0, "the camera has taken this one")
            let target = try turn.pixel(of: below)
            await mac.capture.startGate.open()
            try await turn.pause(.milliseconds(300))
            mac.after(.milliseconds(100)) { $0.move(5, down: Self.rowHeight) }
            try await turn.pause(.milliseconds(400))
            XCTAssertEqual(mac.capture.capturing.count, 1)
            turn.write("@do click \(target)\n@do done \"Done.\"\n")
        }
        try await run(claude, on: mac, watched: nil)
        XCTAssertEqual(mac.clicked, ["Archive", "Next"])
        XCTAssertEqual(claude.turns.count, 2)
    }

    // MARK: - When it ends early

    /// The recording breaks down, and every single picture with it. The camera goes on, and the pixels count in its pictures.
    func testTheCameraGoesOnWhenTheLiveViewFails() async throws {
        let mac = page()
        let claude = MadeUpClaude(clock: clock) { turn in
            switch turn.number {
            case 1:
                mac.capture.failToStart(Self.main, .failed("no more"))
                try mac.capture.stream(of: Self.main).fail(.failed("it broke"))
                turn.write("@do click \(turn.id(of: "button \"Archive\""))\n")
            case 2:
                XCTAssertEqual(turn.pictures.map(\.label), ["Screen 1"], "from the camera")
                turn.write("@do click \(try turn.pixel(of: Self.next))\n")
            default: turn.write("@do click \(try turn.pixel(of: Self.next))\n@do done \"Done.\"\n")
            }
        }
        let outcome = try await run(claude, on: mac)
        XCTAssertEqual(outcome, .done("Done."))
        XCTAssertEqual(mac.clicked, ["Archive", "Next", "Next"])
        XCTAssertEqual(troubles, [.failed("the test has no picture")], "said once, and not tried again in this task")
    }

    /// As after the switch in the panel: the task goes on, and nothing is captured any more.
    func testATaskGoesOnWithoutTheLiveView() async throws {
        let mac = page()
        let claude = MadeUpClaude(clock: clock) { [weak self] turn in
            guard turn.number == 2 else { return turn.write("@do click \(turn.id(of: "button \"Archive\""))\n") }
            XCTAssertEqual(mac.capture.capturing.count, 1)
            await self?.eyes?.stop()
            try await turn.pause(.milliseconds(500))
            XCTAssertEqual(mac.capture.capturing.count, 0)
            turn.write("@do click \(try turn.pixel(of: Self.next))\n" + "@do key cmd+c\n@do done \"Done.\"\n")
        }
        let outcome = try await run(claude, on: mac)
        XCTAssertEqual(outcome, .done("Done."))
        XCTAssertEqual(mac.clicked, ["Archive", "Next"])
        XCTAssertEqual(troubles, [])
    }

    /// In the menu bar, which stops everything.
    func testTheTaskStopsWhenThePersonEndsTheRecording() async throws {
        let mac = page()
        let claude = MadeUpClaude(clock: clock) { turn in
            try mac.capture.stream(of: Self.main).fail(.endedByUser)
            turn.write("@do click \(turn.id(of: "button \"Archive\""))\n")
        }
        do {
            _ = try await run(claude, on: mac)
            XCTFail("nothing may look at the screen any more")
        } catch { XCTAssertTrue(error is CancellationError, "\(error)") }
        XCTAssertEqual(troubles, [.endedByUser])
        XCTAssertEqual(claude.turns.count, 1)
        XCTAssertFalse(asked(mac).contains("picture 1"), "no single picture either")
    }
}
