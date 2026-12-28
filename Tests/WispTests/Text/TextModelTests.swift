import WispCanvas
import WispCore
import XCTest
@testable import Wisp

/// Hundreds of changes in any order, next to a plain list that gets the same ones. Whatever happens, no line is lost, doubled or hidden.
@MainActor
final class TextModelTests: XCTestCase {
    private struct Random: RandomNumberGenerator {
        var state: UInt64
        mutating func next() -> UInt64 {
            state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            return state ^ (state >> 31)
        }
    }

    /// What should be written there: the lines by their numbers.
    private typealias Model = [Int: String]

    private var pointer = CGPoint(x: 300, y: 500)
    private lazy var drawings = Drawings(displays: { [TwoDisplays.laptop] }, pointer: { [unowned self] in pointer })

    private func words(_ random: inout Random) -> String {
        switch Int.random(in: 0 ..< 12, using: &random) {
        case 0: "## Part \(Int.random(in: 0 ..< 99, using: &random))"
        case 1, 2: String(repeating: "a few more words ", count: Int.random(in: 5 ... 40, using: &random)).trimmingCharacters(in: .whitespaces)
        default: "- thing \(Int.random(in: 0 ..< 9_999, using: &random))"
        }
    }

    /// One change, as a draw line and in the model.
    private func change(_ model: inout Model, _ random: inout Random) -> String {
        let (last, text) = (model.keys.max() ?? 0, words(&random))
        switch Int.random(in: 0 ..< 20, using: &random) {
        case 0 ..< 11:
            model[last + 1] = text
            return "@text \"\(text)\"\n"
        case 11 ..< 15:
            guard let number = model.keys.sorted().randomElement(using: &random) else { return "" }
            model[number] = text
            return "@text \(number) \"\(text)\"\n"
        case 15 ..< 17:
            let number = last + Int.random(in: 1 ... 3, using: &random)
            model[number] = text
            return "@text \(number) \"\(text)\"\n"
        default:
            guard model.count > 1, let number = model.keys.sorted().randomElement(using: &random) else { return "" }
            model[number] = nil
            return "@text \(number) \"\"\n"
        }
    }

    private func check(_ model: Model, _ name: String) {
        let boards = drawings.boards
        guard let some = boards.randomElement() else { return XCTAssertTrue(model.isEmpty, name) }
        let sheets = ContinuedText.sheets(of: some, among: boards)
        XCTAssertEqual(sheets.count, boards.count, "\(name): every board is a part of it")
        let lines = ContinuedText.page(of: sheets).lines
        XCTAssertEqual(lines.map(\.number), model.keys.sorted(), name)
        XCTAssertEqual(lines.map { TextLine(reading: model[$0.number] ?? "") }, lines.map(\.content), name)
        XCTAssertEqual(Set(boards.map(\.board.title)).count, boards.count, name)
        for sheet in sheets {
            guard case let .sheet(.text(page)) = sheet.laidOut else { return XCTFail(name) }
            XCTAssertTrue(page.isReadable, "\(name): \(page.em)")
            XCTAssertLessThanOrEqual(sheet.board.page?.lines.count ?? 0, TextLimits.lines)
        }
        for sheet in sheets.dropLast() where sheet.board.page?.lines.count ?? 0 > 1 {
            XCTAssertNotEqual(sheet.board.page?.lines.last?.content.kind, .heading, "\(name): a heading alone")
        }
    }

    func testRandomChangesKeepEveryLine() {
        for seed in 1 ... 12 {
            var (random, model) = (Random(state: UInt64(seed)), Model())
            drawings.forget()
            for turn in 0 ..< 14 {
                // The pointer may be on any of the sheets.
                pointer = Bool.random(using: &random) ? drawings.boards.randomElement(using: &random).map { CGPoint(x: $0.frame.midX, y: $0.frame.midY) } ?? pointer : CGPoint(x: 300, y: 500)
                let before = (boards: drawings.boards, model: model)
                _ = drawings.begin(question: "Change this", on: TwoDisplays.pictures(), isDrawing: true)
                if drawings.boards.isEmpty || Int.random(in: 0 ..< 6, using: &random) == 0 {
                    model = [1: words(&random)]
                    _ = drawings.words(in: "@board text \"Trip\"\n@text \"\(model[1] ?? "")\"\n")
                }
                for step in 0 ..< Int.random(in: 1 ... 25, using: &random) {
                    _ = drawings.words(in: change(&model, &random))
                    check(model, "seed \(seed), turn \(turn), step \(step)")
                }
                if Int.random(in: 0 ..< 5, using: &random) == 0, !before.boards.isEmpty {
                    drawings.withdraw()
                    model = before.model
                    XCTAssertEqual(drawings.boards, before.boards)
                } else {
                    _ = drawings.finish()
                }
                check(model, "seed \(seed), turn \(turn)")
                if testRun?.failureCount ?? 0 > 3 { return }
            }
        }
    }
}
