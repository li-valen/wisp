import XCTest
@testable import WispCore

final class HoldSplitterTests: XCTestCase {
    private func split(_ pieces: [String]) -> [HoldPiece] {
        let (last, found) = pieces.reduce((HoldSplitter(), [HoldPiece]())) { result, piece in
            let (next, new) = result.0.appending(piece)
            return (next, result.1 + new)
        }
        return (found + last.finish()).reduce(into: []) { joined, piece in
            if case let .text(new) = piece, case let .text(old)? = joined.last { joined[joined.count - 1] = .text(old + new) } else { joined += [piece] }
        }
    }

    private func pieces(_ text: String, of length: Int) -> [String] {
        let scalars = Array(text.unicodeScalars)
        return stride(from: 0, to: scalars.count, by: length).map {
            String(String.UnicodeScalarView(scalars[$0 ..< min($0 + length, scalars.count)]))
        }
    }

    func testALineThatHoldsOnlyTheMarkIsTakenOutWhereverTheStreamWasCut() {
        let text = "Where does T send u?\n@hold\n@math \"T(u) = 0\"\nIt goes to zero.\n  @hold \r\nSo does the sum.\n@Hold"
        let whole: [HoldPiece] = [
            .text("Where does T send u?\n"), .hold, .text("@math \"T(u) = 0\"\nIt goes to zero.\n  "), .hold, .text("So does the sum.\n"), .hold,
        ]
        for length in 1 ... text.unicodeScalars.count { XCTAssertEqual(split(pieces(text, of: length)), whole, "pieces of \(length)") }
    }

    /// The worst mistake would be to read the answer out because the mark was not quite where it belongs.
    func testAMarkBehindASentenceOrInFrontOfOneCountsToo() {
        XCTAssertEqual(split(["Look at the kernel. @hold\nIt is zero."]), [.text("Look at the kernel. "), .hold, .text("\nIt is zero.")])
        XCTAssertEqual(split(["Look.\n@hold It is zero."]), [.text("Look.\n"), .hold, .text(" It is zero.")])
        XCTAssertEqual(split(["Look.\n- @hold\nIt is zero."]), [.text("Look.\n- "), .hold, .text("\nIt is zero.")])
    }

    func testOtherWordsPassUnchanged() {
        for text in [
            "The @hold decorator waits.", "Write to me@hold\nnow", "@holder\n", "@node a \"use @hold\"\nHi", "@holding on", "@ho", "@", "a @h",
            "Use @hold.\n", "@board math \"One\"\n@math \"x\"\n", "",
        ] {
            for length in [1, 3, 100] {
                XCTAssertEqual(split(pieces(text, of: length)), text.isEmpty ? [] : [.text(text)], "\(text) in \(length)")
            }
        }
    }

    /// Only what may still become the mark waits, or every sentence would come later.
    func testNothingElseIsHeldBack() {
        XCTAssertEqual(HoldSplitter().appending("Look at the kernel. ").1, [.text("Look at the kernel. ")])
        XCTAssertEqual(HoldSplitter().appending("Look. @ho").1, [.text("Look. ")])
        XCTAssertEqual(HoldSplitter().appending("Look.\n@hold").1, [.text("Look.\n")])
    }
}

final class HintLadderTests: XCTestCase {
    private func ladder(_ held: [String]) -> HintLadder {
        held.enumerated().reduce(HintLadder()) { ladder, rung in
            (rung.offset > 0 ? ladder.endingRung() : ladder).adding(rung.element)
        }
    }

    func testTheRungsComeOneByOne() throws {
        let whole = ladder(["two", "three", "four"]).arrived()
        XCTAssertEqual([whole.heard, whole.left], [1, 3])
        let (second, text) = try XCTUnwrap(whole.next())
        XCTAssertEqual(text, "two")
        XCTAssertEqual([second.heard, second.left], [2, 2])
        XCTAssertEqual([whole.heard, whole.left], [1, 3], "Taking one leaves the old value as it was")
        let (third, next) = try XCTUnwrap(second.next())
        let (last, end) = try XCTUnwrap(third.next())
        XCTAssertEqual([next, end], ["three", "four"])
        XCTAssertEqual([last.heard, last.left], [4, 0])
        XCTAssertNil(last.next())
        XCTAssertFalse(last.hasUnheard)
    }

    func testAHalfRungIsThrownAwayAndRemembered() throws {
        let arriving = ladder(["two", "thr"])
        XCTAssertEqual(arriving.left, 1, "Only whole rungs count")
        let cut = arriving.cut()
        let (second, text) = try XCTUnwrap(cut.next())
        XCTAssertEqual(text, "two")
        XCTAssertNil(second.next())
        XCTAssertTrue(second.hasUnheard, "The person has still not seen the end")
        XCTAssertTrue(second.isCut)
    }

    /// Asked for more before all of it is here.
    func testARungCanBeTakenWhileTheOthersArrive() throws {
        let arriving = ladder(["two", "thr"])
        XCTAssertTrue(arriving.isArriving && arriving.hasUnheard)
        let (second, text) = try XCTUnwrap(arriving.next())
        XCTAssertEqual(text, "two")
        XCTAssertNil(second.next())
        XCTAssertTrue(second.isArriving && second.hasUnheard)
        let whole = second.adding("ee").endingRung().adding("four").arrived()
        XCTAssertEqual([whole.heard, whole.left], [2, 2])
        XCTAssertEqual(whole.next()?.1, "three")
        XCTAssertEqual(whole.cut(), whole, "What is complete cannot be cut off any more")
    }

    func testEmptyRungsDoNotCount() {
        let ladder = HintLadder().endingRung().adding(" \n").endingRung().adding("two\n").endingRung().adding("\n").arrived()
        XCTAssertEqual(ladder.left, 1)
        XCTAssertFalse(HintLadder().arrived().hasUnheard)
    }

    func testAFifthPartBelongsToTheFourth() {
        let whole = ladder(["two\n", "three\n", "four\n", "five\n", "six\n"]).arrived()
        let rungs = sequence(first: whole.next()) { $0?.0.next() }.prefix(while: { $0 != nil }).compactMap { $0?.1 }
        XCTAssertEqual(rungs, ["two\n", "three\n", "four\nfive\nsix\n"])
    }

    /// A ladder can end up in a message by accident, and what is held back must not.
    func testItsDescriptionNamesNoRung() {
        let ladder = ladder(["the kernel is zero", "half"])
        var dumped = ""
        dump(ladder, to: &dumped)
        for text in [String(describing: ladder), String(reflecting: ladder), "\(ladder)", dumped] {
            XCTAssertFalse(text.contains("kernel") || text.contains("half"), text)
        }
    }
}
