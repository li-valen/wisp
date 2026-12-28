import WispCore
import XCTest
@testable import Wisp

/// The shelf itself: its files, what is forgotten, and how fast it is.
@MainActor
final class BoardShelfTests: XCTestCase {
    private var folder = URL(filePath: "/")

    override func setUp() async throws {
        folder = FileManager.default.temporaryDirectory.appending(path: "wisp-shelf-\(UUID().uuidString)", directoryHint: .isDirectory)
    }

    override func tearDown() async throws {
        if FileManager.default.fileExists(atPath: folder.path) { try FileManager.default.removeItem(at: folder) }
    }

    private func shelf() async throws -> BoardShelf {
        let shelf = BoardShelf(folder: folder)
        for _ in 0 ..< 500 where !shelf.isLoaded { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertTrue(shelf.isLoaded)
        return shelf
    }

    private func names() throws -> [String] {
        guard FileManager.default.fileExists(atPath: folder.path) else { return [] }
        return try FileManager.default.contentsOfDirectory(atPath: folder.path).sorted()
    }

    func testABoardIsThereAgainAfterARestart() async throws {
        let first = try await shelf()
        let entries = ShelfFixture.all.enumerated().map { ShelfFixture.entry($1.1, age: Double($0) * 1000, isPinned: $0 == 1) }
        entries.reversed().forEach(first.keep)
        await first.settle()
        let second = try await shelf()
        XCTAssertEqual(second.entries, entries, "Newest first")
        XCTAssertEqual(second.entries.filter { $0.matches("server") }.map(\.kind), ["flow"], "A word inside of a node")
        XCTAssertEqual(second.entries.filter { $0.matches("independent") }.map(\.kind), ["math"], "A word in a note")
    }

    func testAChangeUpdatesTheEntryAndOnlyADrawingChangesItsDay() async throws {
        let shelf = try await shelf()
        let old = ShelfFixture.entry(ShelfFixture.flow, age: 90_000)
        shelf.keep(old)
        shelf.keep(ShelfEntry(id: old.id, title: old.title, kind: old.kind, date: .now, isPinned: true, lines: old.lines))
        XCTAssertEqual(shelf.entries.map(\.date), [old.date])
        XCTAssertTrue(shelf.entries[0].isPinned)
        let later = Date.now
        shelf.keep(ShelfEntry(id: old.id, title: old.title, kind: old.kind, date: later, isPinned: true, lines: old.lines + ["@node z \"New\""]))
        XCTAssertEqual(shelf.entries.count, 1)
        XCTAssertEqual(shelf.entries[0].date.timeIntervalSince(later), 0, accuracy: 0.001)
        await shelf.settle()
        XCTAssertEqual(try names(), ["\(old.id.uuidString).json"])
    }

    func testADamagedFileIsCountedAndLeftAlone() async throws {
        let first = try await shelf()
        first.keep(ShelfFixture.entry(ShelfFixture.flow))
        await first.settle()
        let damaged = folder.appending(path: "\(UUID().uuidString).json")
        try Data("{\"version\" : 1, \"ti".utf8).write(to: damaged)
        try Data("notes".utf8).write(to: folder.appending(path: "readme.txt"))
        let second = try await shelf()
        XCTAssertEqual(second.entries.count, 1)
        XCTAssertEqual(second.unreadable, 1)
        second.remove(second.entries.map(\.id))
        await second.settle()
        XCTAssertEqual(try names(), [damaged.lastPathComponent, "readme.txt"].sorted())
        second.removeAll()
        await second.settle()
        XCTAssertEqual(try names(), ["readme.txt"], "Deleting all boards takes the damaged ones along, and nothing else")
        XCTAssertEqual(second.unreadable, 0)
    }

    func testForgettingLeavesWhatWasPinnedCopiedOrSavedAndOlderBoards() async throws {
        let earlier = try await shelf()
        earlier.keep(ShelfFixture.entry(ShelfFixture.tree))
        await earlier.settle()
        let shelf = try await shelf()
        let (loose, pinned, copied) = (ShelfFixture.entry(ShelfFixture.flow), ShelfFixture.entry(ShelfFixture.chart, isPinned: true), ShelfFixture.entry(ShelfFixture.math))
        shelf.hold(copied.id)  // copied while the answer was still drawing it
        [loose, pinned, copied].forEach(shelf.keep)
        shelf.forgetConversation()
        XCTAssertEqual(Set(shelf.entries.map(\.kind)), ["tree", "chart", "math"])
        await shelf.settle()
        XCTAssertEqual(try names().count, 3)
        shelf.keep(ShelfFixture.entry(ShelfFixture.diagram))
        shelf.forgetConversation()
        XCTAssertEqual(shelf.entries.count, 3, "The rest belongs to no conversation any more")
        await shelf.settle()
    }

    func testMoreThanFiveHundredDropsTheOldest() async throws {
        let shelf = try await shelf()
        let entry = ShelfFixture.entry(ShelfFixture.tree)
        func old(_ age: Int, isPinned: Bool = false) -> ShelfEntry {
            ShelfEntry(title: "\(age)", kind: "tree", date: .now.addingTimeInterval(-Double(age)), isPinned: isPinned, lines: entry.lines)
        }
        shelf.keep(old(9999, isPinned: true))
        (0 ..< 501).reversed().forEach { shelf.keep(old($0)) }
        XCTAssertEqual(shelf.entries.count, BoardShelf.mostBoards)
        XCTAssertEqual(shelf.entries.last?.title, "9999", "A pinned one stays")
        XCTAssertEqual(shelf.entries.dropLast().last?.title, "498")
        await shelf.settle()
        XCTAssertEqual(try names().count, BoardShelf.mostBoards)
    }

    func testAFolderThatCannotBeWrittenIsReported() async throws {
        try Data().write(to: folder.deletingLastPathComponent().appending(path: folder.lastPathComponent, directoryHint: .notDirectory))
        let shelf = BoardShelf(folder: folder)
        shelf.keep(ShelfFixture.entry(ShelfFixture.tree))
        await shelf.settle()
        try await Task.sleep(for: .milliseconds(50))
        XCTAssertTrue(shelf.problem?.hasPrefix("A board could not be kept. ") ?? false, shelf.problem ?? "none")
        XCTAssertEqual(shelf.entries.count, 1, "It is still there until Wisp quits")
    }

    /// The limit holds for a release build: `swift test -c release -Xswiftc -enable-testing --filter BoardShelfTests`.
    func testFiveHundredBoardsAreReadAndSearchedInNoTime() async throws {
        let files = ShelfFiles(folder: folder)
        for index in 0 ..< 500 { try files.write(ShelfFixture.entry(ShelfFixture.all[index % ShelfFixture.all.count].1, age: Double(index))) }
        var best = Duration.seconds(100)
        for _ in 0 ..< 5 {
            let (time, found) = try measured {
                let entries = try files.load().entries
                return (entries.count, entries.filter { $0.matches("kernel basis") }.count)
            }
            XCTAssertEqual(found.0, 500)
            XCTAssertEqual(found.1, (0 ..< 500).filter { $0 % ShelfFixture.all.count == 2 }.count)
            best = min(best, time)
        }
        print("500 boards read and searched in \(best)")
        #if DEBUG
        XCTAssertLessThan(best, .seconds(2))
        #else
        XCTAssertLessThan(best, .milliseconds(100))
        #endif
    }

    private func measured<T>(_ work: () throws -> T) rethrows -> (Duration, T) {
        let start = ContinuousClock.now
        let result = try work()
        return (ContinuousClock.now - start, result)
    }
}
