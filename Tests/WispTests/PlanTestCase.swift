import Foundation
import WispCore
import XCTest
@testable import Wisp

/// Runs the client against `Fixtures/fake-claude`, each test in its own folder under `.build`.
class PlanTestCase: XCTestCase {
    struct Launch {
        let pid: pid_t
        let entry: [String: Any]
    }

    struct Arrival {
        let time: Double
        let bytes: Int
    }

    private(set) var folder = URL(filePath: "/")

    override func setUpWithError() throws {
        let package = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        folder = package.appending(path: ".build/plan-tests/\(UUID().uuidString)", directoryHint: .notDirectory)
        try FileManager.default.createDirectory(at: config, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        let left = try launches().filter { isAlive($0.pid) }
        left.forEach { kill($0.pid, SIGKILL) }
        XCTAssertTrue(left.isEmpty, "Processes left behind: \(left.count)")
        try FileManager.default.removeItem(at: folder)
    }

    var config: URL { folder.appending(path: "config dir", directoryHint: .notDirectory) }

    func setup(command: String? = nil, change: (inout PlanSetup.Limits) -> Void = { _ in }) throws -> PlanSetup {
        let fake = try XCTUnwrap(Bundle.module.url(forResource: "Fixtures", withExtension: nil)).appending(path: "fake-claude")
        var limits = PlanSetup.Limits()
        limits.silence = .seconds(5)
        limits.windDown = .milliseconds(400)
        limits.quit = .milliseconds(300)
        change(&limits)
        return PlanSetup(
            commandCandidates: [URL(filePath: "/nowhere/claude"), URL(filePath: command ?? fake.path)],
            configDirectory: config,
            workDirectory: folder.appending(path: "work", directoryHint: .notDirectory),
            limits: limits
        )
    }

    // MARK: What the fake saw

    func setMode(_ name: String, to value: String = "") throws {
        try Data(value.utf8).write(to: config.appending(path: "mode-\(name)"))
    }

    private func log() throws -> [Launch] {
        let file = config.appending(path: "log.jsonl")
        guard FileManager.default.fileExists(atPath: file.path) else { return [] }
        return try Data(contentsOf: file).split(separator: UInt8(ascii: "\n")).map { line in
            let entry = try XCTUnwrap(JSONSerialization.jsonObject(with: line) as? [String: Any])
            return Launch(pid: pid_t(try XCTUnwrap(entry["pid"] as? Int)), entry: entry)
        }
    }

    func launches() throws -> [Launch] { try log().filter { $0.entry["start"] != nil } }

    /// The content of every question that reached a process: text, or a description of an image.
    func questions() throws -> [[Any]] { try log().compactMap { $0.entry["turn"] as? [Any] } }

    /// Every question, with the process that got it.
    func turns() throws -> [Launch] { try log().filter { $0.entry["turn"] != nil } }

    /// When each question had arrived in full, in seconds since 1970, and how long its line was.
    func arrivals() throws -> [Arrival] {
        try log().compactMap { launch in
            guard let time = launch.entry["received"] as? Double, let bytes = launch.entry["bytes"] as? Int else { return nil }
            return Arrival(time: time, bytes: bytes)
        }
    }

    /// True for zombies too: they still answer signal 0 until someone collects their exit status.
    func isAlive(_ pid: pid_t) -> Bool { kill(pid, 0) == 0 }

    /// Looks on the main thread, where all of it changes: from another one it read a list that was just getting shorter, and crashed once in 200 times.
    /// Whatever was begun there before comes first.
    func eventually(_ what: String, within seconds: Double = 5, _ check: () throws -> Bool) async throws {
        let deadline = Date.now.addingTimeInterval(seconds)
        while Date.now < deadline {
            if try await MainActor.run(body: { try check() }) { return }
            try await Task.sleep(for: .milliseconds(10))
        }
        XCTFail("Never happened: \(what)")
    }

    // MARK: Asking

    static let earlier = [Exchange(user: "hello", assistant: "Hello there.")]

    struct Outcome {
        var pieces: [String] = []
        var error: Error?
        var text: String { pieces.joined() }
        var planError: PlanError? { error as? PlanError }
    }

    func read(_ stream: AsyncThrowingStream<String, Error>) async -> Outcome {
        var outcome = Outcome()
        do {
            for try await piece in stream { outcome.pieces.append(piece) }
        } catch {
            outcome.error = error
        }
        return outcome
    }

    func ask(
        _ client: PlanClient, _ prompt: String, history: [Exchange] = [], model: ClaudeModel = .opus, system: String = "S"
    ) async -> Outcome {
        await read(client.ask(images: [], prompt: prompt, history: history, model: model, system: system))
    }

    /// Starts a question and returns once its first words arrived.
    func askUntilFirstWord(_ client: PlanClient, _ prompt: String) async throws -> AsyncThrowingStream<String, Error>.Iterator {
        var iterator = await client.ask(images: [], prompt: prompt, model: .opus, system: "S").makeAsyncIterator()
        let first = try await iterator.next()
        XCTAssertNotNil(first)
        return iterator
    }
}

extension String {
    /// A question as Claude gets it if nothing else is to be said about it.
    var asSent: String { [HasteNote.text(for: self, model: .sonnet), self].compactMap { $0 }.joined(separator: "\n\n") }
}
