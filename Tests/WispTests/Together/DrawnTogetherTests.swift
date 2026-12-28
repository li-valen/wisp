import WispCanvas
import WispCore
import WispHandsCore
import XCTest
@testable import Wisp

/// Marks that wait for their words, together with what else can happen while Wisp talks: the sound goes off, somebody says something in the middle,
/// the companion is hidden, marks are kept, and there are two displays.
@MainActor
final class DrawnTogetherTests: TogetherTestCase {
    private static let share = "@circle 100 100 80 40 \"Share\"\n", export = "@circle 600 500 80 40 \"Export\"\n"
    private static let sentences = ["It is up here on the right.", "Then you choose this one.", "That is all there is to it."]
    private let hands = NotedHands()

    /// Two marks, each with its sentence, and one sentence more.
    private var two: String { Self.share + Self.sentences[0] + "\n" + Self.export + Self.sentences[1] + "\n" + Self.sentences[2] }

    private typealias Look = (words: String?, marks: [String])

    /// What could be seen together, until it is over.
    private func looks(at app: AppState, _ words: @escaping () -> String?) async throws -> [Look] {
        var looks: [Look] = []
        try await eventually("it is over", within: 40) {
            let look = (words(), self.marks(app))
            if looks.last.map({ $0 != look }) ?? true { looks += [look] }
            return app.phase == .idle
        }
        return looks
    }

    /// A look can fall between the words and the companion, which looks 25 times a second. So a mark may be late, but never early.
    private func check(_ looks: [Look], line: UInt = #line) {
        XCTAssertTrue(looks.contains { $0 == (Self.sentences[0], ["Share"]) }, "\(looks)", line: line)
        XCTAssertTrue(looks.contains { $0 == (Self.sentences[1], ["Export"]) }, "\(looks)", line: line)
        XCTAssertFalse(looks.contains { $0.words == Self.sentences[0] && $0.marks.contains("Export") }, "\(looks)", line: line)
        XCTAssertFalse(looks.contains { $0.marks.count > 1 }, "One at a time: \(looks)", line: line)
    }

    // MARK: - Written

    func testWithTheSoundOffEachMarkComesWithTheSentenceThatIsRead() async throws {
        isMuted.withLock { $0 = true }
        let app = try await wisp()
        answer(two)
        app.ask("Where is it?")
        check(try await looks(at: app) { app.speaker.paper.slip?.text.words })
        XCTAssertEqual(written, Self.sentences)
        XCTAssertEqual(heard.all, [])
        XCTAssertEqual(companion.drawn, 2)
        await app.shutdown()
    }

    /// The first sentence is still heard. The place in the answer is the same for both.
    func testWhenTheSoundGoesOffTheMarksGoOnWithTheReading() async throws {
        voice = patient(1.2)
        let app = try await wisp()
        answer(two)
        app.ask("Where is it?")
        try await eventually("it talks") { self.marks(app) == ["Share"] }
        isMuted.withLock { $0 = true }
        try await eventually("it writes") { !self.written.isEmpty }
        check(try await looks(at: app) { app.speaker.paper.slip?.text.words })
        XCTAssertEqual(written.last, Self.sentences[2])
        XCTAssertEqual(companion.drawn, 2)
        await app.shutdown()
    }
}
