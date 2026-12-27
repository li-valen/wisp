import CoreGraphics
import LiveWatchCore
import WispHandsCore
import XCTest

/// Lists that use one row for another entry, with the hands' real reader: it goes by the app's own objects and their names.
final class ReusedRowTests: WatchedTaskCase {
    private nonisolated static let rowHeight = 60.0

    private static func place(_ row: Int) -> CGRect {
        CGRect(x: 120, y: 100 + Double(row) * rowHeight, width: 420, height: rowHeight)
    }

    /// Rows with a word in each, and beside it what only a look at the screen tells.
    private func list(_ entries: [(name: String, note: String)]) -> MadeUpMac {
        let mac = mac()
        for (row, entry) in entries.enumerated() {
            let place = Self.place(row)
            mac.add(
                MadeUpMac.Thing(id: 10 + row, role: "AXRow", name: entry.name, frame: place, shade: 1, parent: 1),
                MadeUpMac.Thing(
                    id: 30 + row, role: "AXImage", name: entry.note, frame: place.offsetBy(dx: 440, dy: 0), shade: 1, parent: 1
                )
            )
        }
        return mac
    }

    /// The list moves up. What goes out at the top comes in again at the bottom, for other entries.
    private nonisolated static func moveOn(_ mac: MadeUpMac, by count: Int, of all: Int, notes: [String]) {
        for row in 0..<all {
            let new = row < count ? all - count + row : row - count
            for id in [10 + row, 30 + row] {
                mac.move(id, down: Double(new - row) * rowHeight)
                if id >= 30, row < count { mac.change(id) { $0.name = notes[row] } }
            }
        }
    }

    /// Clicks a row by its number, after the list has moved. Returns whether Claude had to look again, and what was clicked.
    private func click(_ row: Int, on mac: MadeUpMac, _ change: @escaping MadeUpMac.Act) async throws -> (turns: Int, id: Int?) {
        let claude = MadeUpClaude(clock: clock) { turn in
            guard turn.number == 1 else {
                XCTAssertTrue(turn.message.contains("no longer there"), turn.message)
                return turn.write("@do done \"It is not there.\"\n")
            }
            mac.after(.milliseconds(200), change)
            try await turn.pause(.milliseconds(500))
            turn.write("@do click e\(row + 1)\n@do done \"Done.\"\n")
        }
        try await run(claude, on: mac)
        return (claude.turns.count, mac.clicks.first?.id)
    }

    func testTheNextMondayIsNotClickedForThisOne() async throws {
        let days = ["Monday", "Tuesday", "Wednesday", "Thursday", "Friday"].map { (name: $0, note: "This week") }
        for count in [1, 2] {
            let mac = list(days)
            let gone = try await click(0, on: mac) { Self.moveOn($0, by: count, of: 5, notes: ["Next week", "Next week"]) }
            XCTAssertNil(gone.id, "\(count) used again")
            XCTAssertEqual(gone.turns, 2)
        }
        let mac = list(days)
        let stayed = try await click(2, on: mac) { Self.moveOn($0, by: 1, of: 5, notes: ["Next week"]) }
        XCTAssertEqual(stayed.id, 12)
        XCTAssertEqual(stayed.turns, 1)
    }

    func testOfManyWithoutANameOnlyTheOneThatWasMeantIsClicked() async throws {
        let notes = ["One page", "Two pages", "A list", "A letter", "A drawing", "A table"]
        for count in 1...2 {
            for row in 0..<6 {
                let mac = list(notes.map { (name: "Untitled", note: $0) })
                let result = try await click(row, on: mac) { Self.moveOn($0, by: count, of: 6, notes: ["A poem", "A plan"]) }
                if row < count {
                    XCTAssertNil(result.id, "row \(row) of \(count) used again")
                } else if count == 1 {
                    XCTAssertEqual(result.id, 10 + row)
                } else {
                    // Four against two is not enough to be sure, so it may cost a turn.
                    XCTAssertTrue(result.id == nil || result.id == 10 + row)
                }
            }
        }
    }

    /// The rows stay, and the page writes the next names into them. This one says "Monday" again.
    func testOtherWordsInTheSameRowsAreOtherRows() async throws {
        let mac = list([("Anna", "Hello"), ("Monday", "Lunch"), ("Paul", "Rent"), ("Monday", "Dentist"), ("Rent", "May")])
        let new = [("Zoe", "Photos"), ("Monday", "Trip"), ("Anna", "Hello"), ("Monday", "Lunch"), ("Paul", "Rent")]
        let result = try await click(1, on: mac) { mac in
            for (row, entry) in new.enumerated() {
                mac.change(10 + row) { $0.name = entry.0 }
                mac.change(30 + row) { $0.name = entry.1 }
            }
        }
        XCTAssertNil(result.id)
        XCTAssertEqual(result.turns, 2)
    }
}
