import CoreGraphics
import XCTest
@testable import WispHandsCore

// More stand-ins for the tests of `HandsLoop`: ones that can be made to wait, move and fail at a chosen moment.

/// Writes each reply with a script, which can wait for something to happen between two pieces.
final class StreamingBrain: HandsBrain, @unchecked Sendable {
    typealias Script = @Sendable (HandsTurn, @escaping @Sendable (String) -> Void) async throws -> Void

    private let lock = NSLock()
    private var asked: [HandsTurn] = []
    private let log: CallLog
    private let script: Script

    init(log: CallLog, script: @escaping Script) {
        self.log = log
        self.script = script
    }

    var turns: [HandsTurn] { lock.withLock { asked } }

    func reply(to turn: HandsTurn) -> AsyncThrowingStream<String, Error> {
        lock.withLock { asked.append(turn) }
        return AsyncThrowingStream { [log, script] continuation in
            let writing = Task {
                do {
                    try await script(turn) { continuation.yield($0) }
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { end in
                if case .cancelled = end { log.add("reply cut") }
                writing.cancel()
            }
        }
    }
}

/// Answers `aim` with a script, which gets the command and how often `aim` was called before.
final class ScriptedListing: ElementListing, @unchecked Sendable {
    typealias Script = @Sendable (HandCommand, Int) throws -> Aim

    private let lock = NSLock()
    private var count = 0
    private let list: ElementList
    private let script: Script

    init(list: ElementList = ElementList(app: nil, elements: []), script: @escaping Script) {
        self.list = list
        self.script = script
    }

    var aims: Int { lock.withLock { count } }

    func begin() {}
    func read() -> ElementList { list }

    func aim(_ command: HandCommand, on screens: [ScreenFrame]) throws -> Aim {
        let earlier = lock.withLock {
            count += 1
            return count - 1
        }
        return try script(command, earlier)
    }
}

/// Carries out each command with a script.
struct ScriptedHands: HandsActing {
    let log: CallLog
    /// What is known afterwards.
    var effect: @Sendable (HandCommand) -> HandsEffect = { _ in .done }
    let script: @Sendable (HandCommand, Aim, InputGate) async throws -> Void

    func perform(_ command: HandCommand, aim: Aim, through gate: InputGate) async throws -> HandsEffect {
        try gate.check()
        log.add("perform \(command)")
        try await script(command, aim, gate)
        return effect(command)
    }
}

/// Two screens side by side.
struct TwoScreens: PictureTaking {
    static let screens = [0, 1600].enumerated().map { index, x in
        ScreenFrame(
            number: index + 1, pixelWidth: 1600, pixelHeight: 1000, frame: CGRect(x: x, y: 0, width: 1600, height: 1000)
        )
    }

    let log: CallLog

    static func all() -> [HandsPicture] {
        screens.map { HandsPicture(jpeg: Data([0xFF]), label: "Screen \($0.number)", screen: $0) }
    }

    func pictures(of screen: Int?) -> [HandsPicture] {
        log.add("pictures \(screen.map(String.init) ?? "all")")
        return Self.all().filter { screen == nil || $0.screen.number == screen }
    }
}

/// Counts how often it was switched on, and says when that happens.
@MainActor
final class CountingWatcher: StopWatching {
    private(set) var starts = 0
    private(set) var onStop: ((StopReason) -> Void)?
    var stillness: @Sendable () -> Duration = { .seconds(60) }
    private let log: CallLog

    init(log: CallLog) { self.log = log }

    func start(_ onStop: @escaping @MainActor (StopReason) -> Void) {
        starts += 1
        self.onStop = onStop
        log.add("watch")
    }

    func stop() {
        onStop = nil
        log.add("stop watching")
    }
}

/// Does what the closures say.
@MainActor
final class ScriptedStage: HandsStage {
    var onHear: (String) -> Void = { _ in }
    var onWillAct: () -> Void = {}
    var onApproach: (Aim) async -> Void = { _ in }
    var onConfirm: (RiskQuestion) async -> Bool = { _ in true }
    private(set) var heard = ""

    func hear(_ text: String) {
        heard += text
        onHear(text)
    }

    func replyEnded() { heard += "|" }
    func willAct() { onWillAct() }
    func approach(_ aim: Aim, for command: HandCommand) async { await onApproach(aim) }
    func confirm(_ question: RiskQuestion) async -> Bool { await onConfirm(question) }
}

/// Everything a loop needs, ready to use. Tests replace the parts they are about.
@MainActor
struct LoopKit {
    let log = CallLog()
    let poster: RecordingPoster
    let watcher = FakeWatcher()
    let stage = FakeStage()

    init(poster: RecordingPoster = RecordingPoster()) {
        self.poster = poster
    }

    func loop(
        _ brain: any HandsBrain, pictures: (any PictureTaking)? = nil, listing: (any ElementListing)? = nil,
        hands: (any HandsActing)? = nil, watcher: (any StopWatching)? = nil, stage: (any HandsStage)? = nil,
        settings: HandsSettings = HandsSettings(), limits: HandsLimits = .standard
    ) -> HandsLoop {
        HandsLoop(
            brain: brain, pictures: pictures ?? FakePictures(log: log), listing: listing ?? FakeListing(log: log),
            hands: hands ?? FakeHands(log: log), settling: InstantSettling(log: log), watcher: watcher ?? self.watcher,
            stage: stage ?? self.stage, poster: poster, settings: settings, limits: limits, mark: .plain
        )
    }

    static let onePicture = [HandsPicture(jpeg: Data([0xFF]), label: "The only screen", screen: FakePictures.screen)]

    var performed: [String] { log.all.filter { $0.hasPrefix("perform") } }
}

extension HandsLoop {
    func run(_ request: String = "Do it") async throws -> HandsOutcome {
        try await run(request, pictures: LoopKit.onePicture)
    }
}

/// Waits until it is so. Fails the test instead of hanging.
func waitUntil(
    _ what: String, file: StaticString = #filePath, line: UInt = #line, _ isSo: @MainActor () -> Bool
) async {
    let deadline = ContinuousClock.now + .seconds(5)
    while await !isSo() {
        guard ContinuousClock.now < deadline else { return XCTFail("Never happened: \(what)", file: file, line: line) }
        await Task.yield()
    }
}

func assertThrows<E: Error & Equatable>(
    _ expected: E, file: StaticString = #filePath, line: UInt = #line, _ work: () async throws -> some Any
) async {
    do {
        _ = try await work()
        XCTFail("Did not throw", file: file, line: line)
    } catch {
        XCTAssertEqual(error as? E, expected, "\(error)", file: file, line: line)
    }
}
