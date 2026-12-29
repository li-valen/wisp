import WispCore
import XCTest
@testable import Wisp

/// Wisp without a key in the hand: made-up ears that hear one sentence each time that they open, a made-up keyboard, and short waits.
@MainActor
class HandsFreeTestCase: TogetherTestCase {
    let hands = NotedHands()

    /// - Parameter sentences: What is said each time that the microphone opens. Nobody says anything after that.
    func listening(_ sentences: [SpokenScript], silence: Duration = .seconds(20)) async throws -> AppState {
        let app = try await ready(sentences, silence: silence)
        app.startHandsFree()
        XCTAssertTrue(app.isHandsFree)
        return app
    }

    func listening(to sentences: String...) async throws -> AppState { try await listening(sentences.map(Self.says)) }

    func ready(_ sentences: [SpokenScript] = [], silence: Duration = .seconds(20)) async throws -> AppState {
        let app = try await wisp(hands)
        ears.turns = sentences
        app.handsFree.timing.silence = silence
        app.handsFree.timing.secondThought = .zero  // or that moment would use up what is said next
        app.connectShortcut()
        return app
    }

    /// Five words a second, a moment after the microphone has opened.
    static func says(_ words: String) -> SpokenScript { says([(words, 300)]) }

    /// - Parameter parts: Words, and when they begin, in milliseconds.
    static func says(_ parts: [(words: String, at: Int)], voice: Double = -26) -> SpokenScript {
        var script = SpokenScript()
        script.voice = voice
        script.timedWords = parts.flatMap { part in
            part.words.split(separator: " ").enumerated().map { .init(String($0.element), part.at + 200 * $0.offset ... part.at + 200 * ($0.offset + 1)) }
        }
        script.finalText = parts.map(\.words).joined(separator: " ")
        return script
    }

    /// One quick tap of the keys.
    func tap(_ app: AppState) { keyboard.play([.hold([.control, .option]), .wait(60), .hold([])], on: app.gate.hotkey) }

    func taps(_ count: Int, _ app: AppState) async throws {
        for _ in 0 ..< count {
            tap(app)
            try await Task.sleep(for: .milliseconds(90))
        }
    }

    func isOver(_ app: AppState, line: UInt = #line) {
        XCTAssertFalse(app.isHandsFree, line: line)
        XCTAssertFalse(app.handsFree.isEarOpen, line: line)
        XCTAssertFalse(app.dictation.isListening, "The microphone is off", line: line)
        XCTAssertEqual(ears.microphones.filter { $0.stoppedAt == nil }.count, 0, line: line)
    }
}
