import CoreGraphics
import LiveWatchCore
import WispHandsCore
import WispHandsFakes
import XCTest

/// The hands' reader with what LiveWatch adds to it. Without that, the look that settles one question makes it blind for the
/// next.
final class PeekingReaderTests: WatchedTaskCase {
    private func place(_ row: Int) -> CGRect { CGRect(x: 600, y: 160 + Double(row) * 60, width: 120, height: 40) }

    /// Messages with a "Delete" each, which only the text beside it tells apart.
    private func messages(_ names: [String]) -> MadeUpMac {
        let mac = mac()
        for (row, name) in names.enumerated() {
            mac.add(
                MadeUpMac.Thing(id: 40 + row, role: "AXGroup", frame: place(row).insetBy(dx: -500, dy: -10), shade: 1, parent: 1),
                MadeUpMac.Thing(
                    id: 20 + row, role: "AXStaticText", name: name, frame: place(row).offsetBy(dx: -480, dy: 0), shade: 1,
                    parent: 40 + row
                ),
                MadeUpMac.Thing(id: 30 + row, name: "Delete", frame: place(row), parent: 40 + row)
            )
        }
        return mac
    }

    func testAPeekTeachesTheReaderNothing() async throws {
        let mac = messages(["Monday", "Tuesday", "Wednesday"])
        let reader = ElementReader(desktop: mac)
        let listing: any ElementListing = reader
        XCTAssertTrue(listing is any ElementPeeking, "this is how LiveWatch finds it")
        let list = try await reader.read()
        let buttons = list.elements.filter { $0.name == "Delete" }
        XCTAssertEqual(buttons.count, 3)
        // Monday is deleted, and the page writes the later names into the same boxes.
        for (row, name) in ["Tuesday", "Wednesday"].enumerated() { mac.change(20 + row) { $0.name = name } }
        mac.remove(42)
        let peeked = try await reader.peek()
        XCTAssertEqual(peeked.elements.filter { $0.name == "Delete" }.map(\.id), buttons.prefix(2).map(\.id))
        do {
            _ = try await reader.aim(.click(.element(buttons[1].id)), on: [Self.main.numbered(1)])
            XCTFail("that one deletes Wednesday now")
        } catch {
            XCTAssertEqual(error as? HandsFailure, .gone)
        }
        _ = try await reader.read()
        _ = try await reader.aim(.click(.element(buttons[1].id)), on: [Self.main.numbered(1)])
    }

    /// The first step aims at a row that has moved beside a video, which takes a second look. The next one is about a button that
    /// belongs to another message by then.
    func testASecondLookForOneStepDoesNotBlindTheNext() async throws {
        let mac = messages(["Monday", "Tuesday", "Wednesday"])
        let row = CGRect(x: 760, y: 200, width: 200, height: 40)
        mac.add(
            MadeUpMac.Thing(id: 60, role: "AXRow", name: "Notes", frame: row, parent: 1),
            MadeUpMac.Thing(id: 61, role: "AXImage", frame: row.offsetBy(dx: 0, dy: 60), parent: 1, isVideo: true)
        )
        let claude = MadeUpClaude(clock: clock) { turn in
            guard turn.number == 1 else {
                XCTAssertTrue(turn.message.contains("no longer there"), turn.message)
                return turn.write("@do done \"I looked again.\"\n")
            }
            let lines = turn.message.split(separator: "\n").filter { $0.contains("button \"Delete\"") }
            let second = try XCTUnwrap(lines.dropFirst().first?.split(separator: " ").first)
            mac.after(.milliseconds(200)) { mac in
                for (row, name) in ["Tuesday", "Wednesday"].enumerated() { mac.change(20 + row) { $0.name = name } }
                mac.remove(42)
            }
            try await turn.pause(.milliseconds(500))
            turn.write("@do click \(turn.id(of: "row \"Notes\""))\n@do click \(second)\n@do done \"Done.\"\n")
        }
        try await run(claude, on: mac)
        XCTAssertEqual(mac.clicked, ["Notes"], "and not Wednesday")
        XCTAssertEqual(claude.turns.count, 2)
    }
}
