import WispCore
import XCTest
@testable import Wisp

/// Listening cannot begin, or cannot go on, while Wisp does something for them.
@MainActor
final class HandsFreeTroubleTests: HandsFreeTestCase {
    private func working(_ sentences: [SpokenScript] = []) async throws -> AppState {
        hands.slows = { if case .type = $0 { .milliseconds(200) } else { .zero } }
        answer("Sure.\n" + (1 ... 24).map { "@do type \"\($0)\"\n" }.joined() + "@do done \"There.\"")
        let app = try await ready(sentences)
        app.taskSlip.timing.patience = .zero
        app.ask("Write it down")
        try await eventually("it writes") { app.isActing && self.hands.performed.count >= 2 && app.drawings.workSlips[.task] != nil }
        return app
    }

    private func taskGoesOn(_ app: AppState, saying words: String?, line: UInt = #line) async throws {
        XCTAssertFalse(app.isHandsFree, line: line)
        XCTAssertTrue(app.isActing, line: line)
        XCTAssertEqual(app.notice, words, line: line)
        XCTAssertEqual(app.drawings.workSlips.shown?.buttons.map(\.name), ["Stop"], line: line)
        let count = hands.performed.count
        try await eventually("it goes on") { self.hands.performed.count > count }
        app.drawings.workSlips.shown?.buttons.first?.press()
        try await eventually("Stop still stops it") { !app.isActing }
        await app.shutdown()
    }

    func testATaskGoesOnIfThereIsNoMicrophone() async throws {
        let app = try await working()
        ears.trouble = .noMicrophone
        app.startHandsFree()
        try await taskGoesOn(app, saying: DictationError.noMicrophone.errorDescription)
    }

    func testATaskGoesOnIfTheMicrophoneIsGoneTheNextTime() async throws {
        let app = try await working()
        app.handsFree.timing.stretch = .milliseconds(300)
        app.startHandsFree()
        try await eventually("it listens") { app.handsFree.isEarOpen }
        ears.trouble = .noMicrophone
        try await eventually("it opens anew") { !app.isHandsFree }
        try await taskGoesOn(app, saying: DictationError.noMicrophone.errorDescription)
    }

    func testATaskGoesOnIfTheSoundWouldGoToApple() async throws {
        let app = try await working()
        ears.soundGoes = .throughApple(Locale(identifier: "da-DK"))
        app.startHandsFree()
        try await taskGoesOn(app, saying: AppState.wordsForThisMacOnly)
    }

    func testWithoutATaskItFailsAsEver() async throws {
        let app = try await ready()
        ears.trouble = .noMicrophone
        app.startHandsFree()
        XCTAssertEqual(app.phase, .failed(DictationError.noMicrophone.errorDescription ?? ""))
        await app.shutdown()
    }
}
