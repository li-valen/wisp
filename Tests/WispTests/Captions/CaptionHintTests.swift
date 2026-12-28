import WispCore
import WispHandsCore
import XCTest
@testable import Wisp

/// Another hint beside the board of the first one, and what Wisp says by itself where the caption of it cannot stay.
@MainActor
final class CaptionHintTests: WrittenTestCase {
    private static let board = "@board math \"The kernel\"\n@math \"T(u) = 0\" \"it is in it\"\n"
    private static let drawn = "@math \"= 0 + 0\" \"both vanish\"\nEach half lands on zero.\n"
    private static let off = "Hints first is off."
    /// What Wisp said by itself while no slip had it, so it hung in the bubble.
    private var bubbles: [String] = []

    /// The first hint was told, and these are held back.
    private func ladder(_ later: String...) async throws -> AppState {
        let app = try app(voice: patientVoice(0.7))
        app.defaults.set(true, forKey: Switch.hintsFirst.rawValue)
        StubAPI.answer = [([Self.board + "What does T do to a sum?\n"] + later).joined(separator: "@hold\n")]
        app.ask("How do I do exercise 7?")
        try await finish(app)
        XCTAssertEqual(captioned, [])
        bubbles = []
        app.$notice.compactMap { $0 }.sink { [weak self, weak app] in if app?.speaker.shows($0) == false { self?.bubbles += [$0] } }.store(in: &watching)
        return app
    }

    private func ask(_ app: AppState, _ sentence: String) async throws {
        let count = spoken.count
        app.ask(sentence)
        try await eventually("it is told") { self.spoken.count > count }
        try await finish(app)
    }

    func testAHintThatIsOnlySaidHasItsCaptionBesideTheBoardOfTheFirstOne() async throws {
        let app = try await ladder("Linearity is the idea, so look at both halves.\n", Self.drawn)
        try await ask(app, "Another hint")
        XCTAssertEqual(captioned, ["Linearity is the idea, so look at both halves."])
        XCTAssertEqual(app.drawings.boards.count, 1)
        await app.shutdown()
    }

    func testAHintThatDrawsHasNone() async throws {
        let app = try await ladder(Self.drawn, "So the sum stays inside.\n")
        try await ask(app, "Another hint")
        XCTAssertEqual(captioned, [])
        XCTAssertEqual(app.drawings.boards.first?.board.math.lines.count, 2)
        await app.shutdown()
    }

    /// The rest is drawn before anybody could read a caption.
    func testThatHintsAreOffHangsInTheBubble() async throws {
        for (later, captions) in [(Self.drawn, [String]()), ("Linearity splits the sum.\n", ["Linearity splits the sum."])] {
            let app = try await ladder(later), before = captioned.count
            try await ask(app, "Just give me the answers")
            XCTAssertEqual(bubbles, [Self.off])
            XCTAssertEqual(captioned.dropFirst(before), captions[...], "never twice")
            await app.shutdown()
        }
    }

    // MARK: The end of a task

    /// Claude may have nothing to add to what it said at the beginning.
    func testTheEndOfALongTaskIsSeen() async throws {
        let app = try app(hands: NotedHands(commandTime: .seconds(3)), voice: patientVoice(0.4))
        app.$notice.compactMap { $0 }.sink { [weak self, weak app] in if app?.speaker.shows($0) == false { self?.bubbles += [$0] } }.store(in: &watching)
        StubAPI.script([["Okay, I am saving it.\n", StepMark.ofThisLaunch.text + " key cmd+s\n"], []])
        app.ask("Save this for me")
        try await finish(app)
        XCTAssertEqual(captioned, ["Okay, I am saving it."])
        XCTAssertEqual(bubbles.last, "Okay, I am saving it.", "The slip went long ago")
        await app.shutdown()
    }
}
