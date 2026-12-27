import HeadStartFakes
import XCTest
@testable import HeadStartCore

/// One `HeadStart` with a clock and a Mac that only exist in the test.
@MainActor
class HeadStartTestCase: XCTestCase {
    struct Lost: Error, Equatable {}

    let clock = VirtualClock()
    private(set) var work: ScriptedWork!
    private(set) var headStart: HeadStart<ScriptedWork>!
    /// What the voice, the canvas and the hands got to see, and when.
    private(set) var heard: [(at: Moment, text: String)] = []
    private(set) var troubles: [HeadStartTrouble] = []

    func start(
        record: GuessRecord = GuessRecord(), settings: HeadStartSettings = .standard,
        reply: @escaping @MainActor (String) -> ScriptedWork.Reply = { ScriptedWork.Reply("Answer to \($0).\n") }
    ) {
        work = ScriptedWork(clock: clock, reply: reply)
        headStart = HeadStart(work: work, clock: clock, settings: settings, record: record)
        headStart.onTrouble = { [weak self] in self?.troubles += [$0] }
    }

    func run(_ milliseconds: Int) async { await clock.run(until: .milliseconds(milliseconds)) }

    /// Says the words one after the other, a word every 200 ms, and returns when the last one was recognized.
    @discardableResult
    func say(_ text: String, from start: Int) async -> Int {
        var (time, said) = (start, "")
        for word in text.split(separator: " ") {
            await run(time)
            said += (said.isEmpty ? "" : " ") + word
            headStart.heard(said)
            time += 200
        }
        return time - 200
    }

    /// Lets go of the keys, and hands in the final transcript 300 ms later, as Wisp does.
    @discardableResult
    func finish(at release: Int, with final: String) async throws -> Settled<ScriptedWork> {
        await run(release)
        headStart.released()
        await run(release + 300)
        return try await settle(on: final)
    }

    /// Waits for the decision, letting the clock go on only if a look has to be waited for. Then listens to the early reply, if
    /// it is one.
    func settle(on final: String) async throws -> Settled<ScriptedWork> {
        var isDecided = false
        let settling = Task {
            defer { isDecided = true }
            return try await headStart.settle(on: final)
        }
        await clock.settle()
        if !isDecided { await clock.run(until: clock.now + work.lookTime) }
        let found = try await settling.value
        let settled = try XCTUnwrap(found, "no hold is there")
        if case let .early(guess) = settled {
            guess.reply.release { [weak self] news in
                guard let self, case let .text(text) = news else { return }
                self.heard += [(self.clock.now, text)]
            }
        }
        return settled
    }

    /// The answer as the app gets it, letting the clock go on for as long as a look takes.
    func answer(to final: String) async throws -> HeadStartAnswer<ScriptedWork> {
        let answering = Task { try await headStart.answer(to: final) }
        await clock.run(until: clock.now + work.lookTime)
        let answer = try await answering.value
        return try XCTUnwrap(answer, "no hold is there")
    }

    /// When a request with these words went out.
    func asked(_ words: String) -> Moment? {
        work.moment { if case .asked(words, _) = $0 { return true } else { return false } }
    }

    /// The look that the question or the right guess was asked with.
    func look(of settled: Settled<ScriptedWork>) -> ScriptedWork.Look {
        switch settled {
        case .early(let guess): return guess.look
        case .fresh(let look): return look
        }
    }

    var heardText: String { heard.map(\.text).joined() }

    func assertEarly(
        _ settled: Settled<ScriptedWork>, words: String, file: StaticString = #filePath, line: UInt = #line
    ) {
        guard case let .early(guess) = settled else { return XCTFail("asked anew", file: file, line: line) }
        XCTAssertEqual(guess.words, words, file: file, line: line)
    }

    func assertFresh(_ settled: Settled<ScriptedWork>, file: StaticString = #filePath, line: UInt = #line) {
        guard case .fresh = settled else { return XCTFail("used a guess", file: file, line: line) }
        XCTAssertTrue(heard.isEmpty, "nothing of a wrong guess may be seen", file: file, line: line)
    }
}
