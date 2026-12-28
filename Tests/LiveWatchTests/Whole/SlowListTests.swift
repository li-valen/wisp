import CoreGraphics
import LiveWatchCore
import WispHandsCore
import XCTest

/// A list of messages, each with a "Delete". What stands beside a button tells them apart, and an app may be too slow to say it in time.
final class SlowListTests: WatchedTaskCase {
    private func place(_ row: Int) -> CGRect { CGRect(x: 600, y: 160 + Double(row) * 60, width: 120, height: 40) }

    private func messages() -> MadeUpMac {
        let mac = mac()
        for (row, name) in ["Monday", "Tuesday", "Wednesday"].enumerated() {
            mac.add(
                MadeUpMac.Thing(id: 40 + row, role: "AXGroup", frame: place(row).insetBy(dx: -500, dy: -10), shade: 1, parent: 1),
                MadeUpMac.Thing(id: 20 + row, role: "AXStaticText", name: name, frame: place(row).offsetBy(dx: -480, dy: 0), shade: 1, parent: 40 + row),
                MadeUpMac.Thing(id: 30 + row, name: "Delete", frame: place(row), parent: 40 + row)
            )
        }
        return mac
    }

    /// The first message is gone, and the page shows the others in the same rows, one further up.
    @Sendable private nonisolated static func moveUp(_ mac: MadeUpMac) {
        for (row, name) in ["Tuesday", "Wednesday"].enumerated() { mac.change(20 + row) { $0.name = name } }
        mac.remove(42)
    }

    /// The second "Delete" was Tuesday's when Claude got the list, and is Wednesday's when it is about to be clicked.
    func testTheButtonOfAnotherMessageIsNotClicked() async throws {
        for delay in [0, 10] {
            readerDelay = .milliseconds(delay)
            let mac = messages()
            let claude = MadeUpClaude(clock: clock) { turn in
                guard turn.number == 1 else { return turn.write("@do done \"I looked again.\"\n") }
                let lines = turn.message.split(separator: "\n").filter { $0.contains("button \"Delete\"") }
                let second = try XCTUnwrap(lines.dropFirst().first?.split(separator: " ").first)
                mac.after(.milliseconds(200), Self.moveUp)
                try await turn.pause(.milliseconds(500))
                turn.write("@do click \(second)\n@do done \"Done.\"\n")
            }
            try await run(claude, on: mac)
            XCTAssertEqual(mac.clicked, [], "with \(delay) ms for each look")
            XCTAssertEqual(claude.turns.count, 2, "Claude looks again")
        }
    }
}
