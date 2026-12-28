import WispCanvas
import WispCore
import XCTest
@testable import Wisp

/// "What should I answer?", with the mail in front that it is about. Two lines need no paper of 330 points across the middle of it.
@MainActor
final class TextRoomTests: XCTestCase {
    private static let title = "@board text \"To Priya\"\n", first = "@text \"The Mill is fine with me.\"\n", second = "@text \"See you on Friday.\"\n"
    private var time = 0.0
    private lazy var drawings: Drawings = {
        let drawings = Drawings(displays: { [TwoDisplays.laptop] }, pointer: { CGPoint(x: 300, y: 900) })
        drawings.now = { [unowned self] in Date(timeIntervalSinceReferenceDate: time) }
        drawings.voice = { 0 }
        return drawings
    }()

    private func begin(readingAbove line: Int? = nil) throws {
        _ = drawings.begin(question: "What should I answer?", on: Array(TwoDisplays.pictures().prefix(1)), isDrawing: true)
        guard let line else { return }
        let size = TwoDisplays.laptop.frame.size
        let context = try XCTUnwrap(CGContext(
            data: nil, width: Int(size.width), height: Int(size.height), bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue
        ))
        context.setFillColor(gray: 1, alpha: 1)
        context.fill(CGRect(origin: .zero, size: size))
        context.setFillColor(gray: 0, alpha: 1)
        for y in stride(from: line, to: 940, by: 12) { for x in stride(from: 40, to: 1480, by: 8) { context.fill(CGRect(x: x, y: y, width: 4, height: 6)) } }
        let texture = ScreenTexture(try XCTUnwrap(context.makeImage()), size: size)
        drawings.screens = drawings.screens.map { $0.with(texture: texture) }
    }

    private func write(_ lines: String...) { lines.forEach { _ = drawings.words(in: $0) } }
    private var texts: [[String]] { drawings.boards.map { $0.page?.plainText.split(separator: "\n").map(String.init) ?? [] } }

    func testAShortTextOpensAsLargeAsItIsWhereNothingIsToBeRead() throws {
        try begin(readingAbove: 500)
        write(Self.title, Self.first, Self.second)
        XCTAssertTrue(drawings.boards.isEmpty, "More may come")
        write("I said yes.\n")
        XCTAssertEqual(texts, [["The Mill is fine with me.", "See you on Friday."]])
        let board = try XCTUnwrap(drawings.boards.first)
        XCTAssertLessThan(board.paper.height, 220)
        XCTAssertGreaterThan(board.paper.width, 600, "Its lines break where they always did")
        XCTAssertLessThan(board.frame.maxY, 500)
        _ = drawings.finish()
        XCTAssertEqual(drawings.boards.first?.frame, board.frame)
    }

    /// Whoever writes for longer than a moment writes a long one.
    func testALongTextOpensAfterAMomentWithRoomToGrow() throws {
        try begin()
        write(Self.title, Self.first)
        XCTAssertTrue(drawings.boards.isEmpty)
        time += 0.7
        write(Self.second)
        XCTAssertEqual(drawings.boards.first?.paper.height, 330)
        write("@text \"One more.\"\n")
        XCTAssertEqual(texts.first?.count, 3)
        XCTAssertEqual(drawings.boards.first?.paper.height, 330)
    }

    func testItOpensAlsoIfNothingMoreComesForAWhile() async throws {
        try begin()
        write(Self.title, Self.first)
        for _ in 0 ..< 100 where drawings.boards.isEmpty { try await Task.sleep(for: .milliseconds(20)) }
        XCTAssertEqual(texts, [["The Mill is fine with me."]])
        write(Self.second)
        XCTAssertEqual(texts, [["The Mill is fine with me.", "See you on Friday."]])
        XCTAssertEqual(drawings.boards.first?.paper.height, 330)
    }

    func testWhateverComesNextFindsItThere() throws {
        let ends: [(String, (Drawings) -> Void)] = [
            ("the end", { _ = $0.finish() }), ("the end of a reply", { _ = $0.endReply() }), ("a stop", { $0.stop() }),
            ("another board", { _ = $0.words(in: "@board flow \"Then\"\n@node a \"Send it\" start\n") }), ("a node", { _ = $0.words(in: "@node a \"Send it\" start\n") }),
            ("another text", { _ = $0.words(in: "@board text \"To Sam\"\n") }),
        ]
        for (what, end) in ends {
            try begin()
            write(Self.title, Self.first)
            end(drawings)
            XCTAssertEqual(texts.first, ["The Mill is fine with me."], what)
            XCTAssertLessThan(try XCTUnwrap(drawings.boards.first).paper.height, 220, what)
            drawings.forget()
        }
    }

    func testWhatIsTakenBackOrClearedIsNeverSeen() throws {
        for end in [{ $0.withdraw() }, { $0.forget() }, { _ = $0.words(in: "@clear\nNever mind.\n") }] as [(Drawings) -> Void] {
            try begin()
            write(Self.title, Self.first)
            end(drawings)
            XCTAssertTrue(drawings.boards.isEmpty)
            drawings.forget()
        }
    }

    /// It only gets larger when something has no room, and its lines stay where they are.
    func testMoreOfItLaterStaysOnTheSameBoard() throws {
        try begin(readingAbove: 500)
        write(Self.title, Self.first, Self.second, "I said yes.\n")
        _ = drawings.finish()
        let before = try XCTUnwrap(drawings.boards.first)
        _ = drawings.begin(question: "Make the text longer", on: Array(TwoDisplays.pictures().prefix(1)), isDrawing: true)
        for number in 3 ... 6 { write("@text \"And so on, number \(number).\"\n") }
        _ = drawings.finish()
        let after = try XCTUnwrap(drawings.boards.first)
        XCTAssertEqual([drawings.boards.count, after.page?.lines.count ?? 0], [1, 6])
        XCTAssertEqual(after.frame.minX, before.frame.minX)
        XCTAssertEqual(after.paper.width, before.paper.width)
        XCTAssertEqual(after.paper.height, 330)
    }
}
