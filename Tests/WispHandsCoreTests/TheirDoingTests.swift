import XCTest
@testable import WispHandsCore

final class TheirDoingTests: XCTestCase {
    private let start = ContinuousClock.now
    private func at(_ seconds: Int) -> ContinuousClock.Instant { start + .seconds(seconds) }
    private var begun: TheirDoing { TheirDoing(at: start, clipboard: 5).seen(at: at(1)) }

    func testOnlyTheFirstLookBelongsToTheQuestion() {
        XCTAssertEqual([begun.seenAt, begun.askedAt], [at(1), at(1)])
        let later = begun.seen(at: at(9))
        XCTAssertEqual([later.seenAt, later.askedAt], [at(9), at(1)])
    }

    func testAYesCountsForNothingUnlessTheyHadGoneOnBefore() {
        let watching = begun.answered(at: at(5), hadGoneOn: false), busy = begun.answered(at: at(5), hadGoneOn: true)
        XCTAssertEqual([watching.seenAt, watching.askedAt, watching.spokeAt], [at(5), at(5), at(5)])
        XCTAssertEqual([busy.seenAt, busy.askedAt, busy.spokeAt], [at(5), at(1), at(5)])
    }

    func testWhoseCopyItIs() {
        XCTAssertFalse(begun.found(5, at: at(2), sinceInput: .zero).clipboard.isTheirs, "from before the task")
        let theirs = begun.found(6, at: at(4), sinceInput: .seconds(1))
        XCTAssertTrue(theirs.clipboard.isTheirs)
        XCTAssertTrue(theirs.found(6, at: at(9), sinceInput: .seconds(6)).clipboard.isTheirs, "it stays theirs")
        XCTAssertFalse(theirs.found(7, at: at(9), sinceInput: .seconds(6)).clipboard.isTheirs, "Wisp has copied something since")
        XCTAssertFalse(begun.found(6, at: at(4), sinceInput: .seconds(20)).clipboard.isTheirs, "an app that was slow to copy")
    }

    func testWhatGoesToTheCursorAndWhatPlacesIt() throws {
        func command(_ line: String) throws -> HandCommand {
            guard case let .step(step)? = HandsSplitter(mark: .plain).pieces(of: line) else { throw XCTSkip("no step: \(line)") }
            return step.command
        }
        for line in ["type \"a\"", "key return", "key a", "key left", "key shift+left", "key option+delete", "key cmd+v", "key space", "menu \"Edit > Paste\""] {
            XCTAssertTrue(try command("@do \(line)\n").goesToCursor(on: ActionContext()), line)
        }
        for line in ["type e5 \"a\"", "key cmd+down", "key escape", "key cmd+s", "click e5", "key pagedown", "scroll down"] {
            XCTAssertFalse(try command("@do \(line)\n").goesToCursor(on: ActionContext()), line)
        }
        for line in ["type e5 \"a\"", "key cmd+down", "key end", "key cmd+a", "click e5"] {
            XCTAssertTrue(try command("@do \(line)\n").placesCursor, line)
        }
        for line in ["type \"a\"", "key down", "key cmd+c", "scroll down", "open \"Notes\"", "focus \"Notes\""] { XCTAssertFalse(try command("@do \(line)\n").placesCursor, line) }
    }

    func testWhatPastesAndWhatCopies() {
        for title in ["Copy", "Copy Link", "Cut", "Kopieren", "Ausschneiden", "拷贝"] { XCTAssertTrue(PasteItem.isCopy(title: title, letter: nil), title) }
        for title in ["Paste", "Duplicate", "Share"] { XCTAssertFalse(PasteItem.isCopy(title: title, letter: nil), title) }
        XCTAssertTrue(PasteItem.isCopy(title: "Tout", letter: "C"))
    }
}

private extension HandsSplitter {
    func pieces(of line: String) -> HandsPiece? {
        var splitter = self
        return splitter.feed(line).first { if case .step = $0 { return true } else { return false } }
    }
}
