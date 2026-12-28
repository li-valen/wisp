import WispCanvas
import WispCore
import WispHandsCore
import WispVisuals
import XCTest
@testable import Wisp
@testable import WispPlayer

/// Short sentences in the middle of an answer that still has something to show: a mark that waits for its words, or a board that plays.
@MainActor
final class BesideDrawingTests: TogetherTestCase {
    private final class Device: @unchecked Sendable {
        private let lock = NSLock()
        private var now = SoundLevel(volume: 0.5, isMuted: false)
        var level: SoundLevel { get { lock.withLock { now } } set { lock.withLock { now = newValue } } }
    }

    private static let sentences = ["It is up here on the right.", "In the list you choose this one.", "And that is all there is to it."]
    private static let export = "@circle 600 500 80 40 \"Export\"\n"
    private static let two = "@circle 100 100 80 40 \"Share\"\n" + sentences[0] + "\n" + export + sentences[1] + "\n" + sentences[2]
    private static let slope = "@board plot \"Closing in\" -1..3 -1..7 play\n@put f x^2 \"x^2\"\n@put h 0.01 \"h\"\n@put l 1+(f(1+h)-f(1))/h*(x-1)\n"
        + sentences[0] + "\n@move run h 1.5 slow\n" + sentences[1] + "\n" + sentences[2]

    private let hands = NotedHands(), device = Device(), card = SeenCard()

    /// - Parameter replies: What Claude writes, one for each question.
    private func opened(_ replies: String..., hearing words: String? = nil) async throws -> AppState {
        StubAPI.reset()
        StubAPI.script(replies.map { [$0.replacingOccurrences(of: "@do ", with: StepMark.ofThisLaunch.text + " ")] })
        voice = patient(1.2, canPause: true)
        let app = try await wisp(hands, hearing: words)
        app.drawings.motion.reducesMotion = { false }
        app.instant.knob = SoundKnob(level: { [device] in device.level }, turn: { [device] level in
            device.level = level
            return true
        })
        return app
    }

    /// Returns while the first mark is there and the second still waits.
    private func marking(_ app: AppState) async throws {
        app.ask("Where is it?")
        try await eventually("the first mark, and all of it is here") { self.marks(app) == ["Share"] && app.draft == nil }
        XCTAssertEqual(app.drawings.screens.flatMap(\.waiting).count, 1)
    }

    /// Returns while the board plays, with the player of it.
    private func playing(_ app: AppState) async throws -> StagePlayer {
        app.ask("What is a slope?")
        try await eventually("the board is there") { app.drawings.boards.last?.board.stage != nil }
        let player = try XCTUnwrap(app.drawings.boards.last.flatMap { app.drawings.motion.player(for: $0.id) })
        player.attach(card)
        try await eventually("it moves", within: 20) { player.show.isRunning }
        return player
    }

    // MARK: - The volume

    // MARK: - Copying

    // MARK: - What ends the answer

    // MARK: - Keys, Escape and pairs of things

    /// Escape while something is done beside an answer that plays: the task has it, and pressed twice all of it is over.
    func testEscapeTwiceEndsTheCommandTheAnswerAndThePlay() async throws {
        hands.slows = { _ in .seconds(5) }
        let app = try await opened(Self.slope)
        let player = try await playing(app)
        app.ask("press command B")
        try await eventually("it is pressed") { self.hands.performed.count == 1 && app.drawings.isActing }
        XCTAssertFalse(DrawingWindows.takesEscape(
            for: app.drawings.boards, isPointerOnBoard: true, isPanelTyping: false, isActing: app.drawings.isActing, isTalking: true, isMoving: true
        ), "It is for the app in front")
        hands.watcher.onStop?(.escape)
        try await eventually("all of it is over") { app.phase == .idle && app.commandAtWork == nil && !app.drawings.isActing }
        XCTAssertFalse(player.isOpen)
        XCTAssertNil(app.paused)
        XCTAssertEqual(app.notice, AppState.wordsForStopped)
        let said = heard.all.count
        try await Task.sleep(for: .milliseconds(1500))
        XCTAssertEqual(heard.all.count, said)
        await app.shutdown()
    }

}
