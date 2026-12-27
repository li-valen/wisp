import XCTest
@testable import WispHandsCore

/// The lines with which Claude asks to read. They are no steps, and nothing about them can be a command.
final class PageLineTests: XCTestCase {
    private func piece(_ line: String) -> [HandsPiece] { HandLine.pieces(in: "@do \(line)", mark: .plain) }

    func testEveryWayToAsk() {
        let ways: [(String, PageWish)] = [
            ("read page", .text), ("read page \"refund policy\"", .passages(about: "refund policy")), ("read html", .code),
            ("read html e12", .element(.element(ElementID(12)))), ("read html 640 312", .element(.pixel(PicturePixel(x: 640, y: 312)))),
            ("read html 640,312 s2", .element(.pixel(PicturePixel(x: 640, y: 312, screen: 2)))), ("read html \"Sign up\"", .named("Sign up")),
            ("READ Page", .text),
        ]
        for (line, wish) in ways { XCTAssertEqual(piece(line), [.read(wish)], line) }
    }

    func testAnythingElseMakesNoSense() {
        for line in ["read", "read pages", "read page e12", "read html e12 e13", "read page \"\"", "read html \"  \"", "read page sends", "read page \"a\" \"b\"",
                     "read html \"\(String(repeating: "a", count: 201))\""] {
            XCTAssertEqual(piece(line), [.unreadable], line)
        }
    }

    func testAStepBeforeItStaysAStep() {
        XCTAssertEqual(piece("click e1 @do read page"), [.step(HandStep(.click(.element(ElementID(1))))), .read(.text)])
    }

    func testIsTakenOutOfTheWordsWhereverTheReplyIsCut() {
        let reply = "Let me read it.\n@do read page\n"
        for length in 1...reply.count {
            var splitter = HandsSplitter(mark: .plain)
            let characters = Array(reply)
            var pieces: [HandsPiece] = stride(from: 0, to: characters.count, by: length).flatMap {
                splitter.feed(String(characters[$0..<min($0 + length, characters.count)]))
            }
            pieces += splitter.finish()
            XCTAssertEqual(pieces.last, .read(.text), "cut after \(length)")
            XCTAssertEqual(HandsSplitter.words(in: reply, mark: .plain), "Let me read it.\n")
        }
    }
}
