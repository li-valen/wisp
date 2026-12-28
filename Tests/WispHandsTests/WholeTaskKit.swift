import Foundation
import LiveWatchFakes
import WispHandsCore
import XCTest
@testable import LiveWatchCore
@testable import WispHands

/// Stands in for Claude. Its script sees only what Claude would: the text of the turn. What it writes arrives in small pieces.
final class ScriptedModel: HandsBrain, @unchecked Sendable {
    typealias Write = @Sendable (String) -> Void
    /// Gets the number of the turn and the message.
    typealias Script = @Sendable (Int, String, Write) async throws -> Void

    private let lock = NSLock()
    private var asked: [String] = []
    private var shown: [[String]] = []
    private let pieceLength: Int
    private let script: Script

    init(pieceLength: Int = 6, _ script: @escaping Script) {
        self.pieceLength = pieceLength
        self.script = script
    }

    /// What the pictures of each turn are called.
    var pictures: [[String]] { lock.withLock { shown } }
    /// The text of each turn.
    var messages: [String] { lock.withLock { asked } }

    func reply(to turn: HandsTurn) -> AsyncThrowingStream<String, Error> {
        let message = HandsPrompt.message(for: turn)
        lock.withLock {
            asked.append(message)
            shown.append(turn.look.pictures.map(\.label))
        }
        return AsyncThrowingStream { [script, pieceLength] continuation in
            let writing = Task {
                do {
                    try await script(turn.number, message) { text in
                        let characters = Array(text)
                        for start in stride(from: 0, to: characters.count, by: pieceLength) {
                            continuation.yield(String(characters[start..<min(start + pieceLength, characters.count)]))
                        }
                    }
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in writing.cancel() }
        }
    }
}

extension String {
    /// The number of the listed element that is described like this, such as `button "Send"`. "e0" when there is none, which
    /// no list ever has.
    func id(of element: String) -> String {
        for line in split(separator: "\n") {
            let words = line.split(separator: " ", maxSplits: 1)
            if words.count == 2, words[0].hasPrefix("e"), words[1].hasPrefix(element) { return String(words[0]) }
        }
        return "e0"
    }
}

@MainActor
final class MacStage: HandsStage {
    var onApproach: (Aim) async -> Void = { _ in }
    var onConfirm: (RiskQuestion) async -> Bool = { _ in
        XCTFail("Nobody expected a question")
        return false
    }
    var onFailure: () -> Void = {}
    private(set) var heard = ""
    private(set) var waits: [HandsWait?] = []
    /// What was opened and stayed behind, as the person was told, and where the last one is.
    private(set) var behind: [String] = [], sight: Sight?

    /// What came up while they typed and went back, by its process.
    private(set) var wentBack: [Int32?] = []

    func wentBack(_ app: Int32) { wentBack.append(app) }
    private(set) var replacedClipboards = 0
    func hasReplacedClipboard() { replacedClipboards += 1 }
    func isOutOfSight(_ app: String, _ sight: Sight) {
        behind.append(app)
        self.sight = sight
    }
    func waits(for wait: HandsWait?) { if waits.last ?? nil != wait { waits.append(wait) } }
    func hear(_ text: String) { heard += text }
    func replyEnded() {}
    func stepFailed(_ failure: HandsFailure) { onFailure() }
    func approach(_ aim: Aim, for command: HandCommand) async { await onApproach(aim) }
    func confirm(_ question: RiskQuestion) async -> Bool { await onConfirm(question) }
}

@MainActor
final class MacWatcher: StopWatching {
    private(set) var onStop: ((StopReason) -> Void)?

    func start(_ onStop: @escaping @MainActor (StopReason) -> Void) { self.onStop = onStop }
    func stop() { onStop = nil }
}

struct NoCamera: PictureTaking {
    static let pictures = [HandsPicture(jpeg: Data([0xFF]), label: "The only screen", screen: FakeMac.screen)]

    func pictures(of screen: Int?) -> [HandsPicture] { Self.pictures }
    func pictures(of screen: Int, only window: Int) -> [HandsPicture] {
        [HandsPicture(jpeg: Data([0xFF]), label: "Window \(window)", screen: FakeMac.screen)]
    }
}

/// The whole package on a made-up Mac, with a made-up Claude, user and watcher.
@MainActor
final class WholeTaskKit {
    let mac: FakeMac
    let stage = MacStage()
    let watcher = MacWatcher()
    let model: ScriptedModel
    let loop: HandsLoop
    let reader: ElementReader<FakeMac>, tools: HandsTools

    /// `sleep` stands for the pauses between events, `settling` for waiting until the screen has reacted. `isWatched`: with the parts of the live view
    /// around the reader and the settler, as in the app, but without a picture.
    init(
        _ mac: FakeMac, settling: (any ScreenSettling)? = nil, isWatched: Bool = false,
        sleep: @escaping InputRunner.Sleep = InputRunner.exactSleep, limits: HandsLimits = .standard, apps: (any AppOpening)? = nil,
        camera: any PictureTaking = NoCamera(), model: ScriptedModel
    ) {
        self.mac = mac
        self.model = model
        let (reader, hands) = Self.hands(on: mac, apps: apps, sleep)
        self.reader = reader
        var listing: any ElementListing = reader, settler = settling ?? ScreenSettler(events: MacEvents(mac: mac))
        if isWatched {
            listing = TrackedListing(listing: reader, sent: FakeSentPictures([]), frames: FakeFeed())
            settler = LiveSettler(events: settler, changes: FakeChanges()) { await reader.lastSight() == .inFront }
        }
        tools = HandsTools(listing: listing, hands: hands, settling: settler, watcher: watcher, poster: mac, person: mac.person, didForThem: { [mac] in mac.didForThem($0) }, letsStay: { hands.mayStay() })
        loop = HandsLoop(
            brain: model, pictures: camera, stage: stage, tools: tools,
            settings: HandsSettings(), limits: limits, mark: .plain
        )
    }

    private static func hands(on mac: FakeMac, apps: (any AppOpening)?, _ sleep: @escaping InputRunner.Sleep) -> (ElementReader<FakeMac>, MacHands<FakeMac>) {
        let reader = ElementReader(desktop: mac, waking: mac)
        return (reader, MacHands(
            desktop: mac, node: { await reader.node(for: $0) }, apps: apps ?? mac, fronts: mac.fronts, lender: mac.lender, waking: mac,
            pauseInputMethod: { [mac] in
                mac.lock.withLock { mac.inputMethodPauses += 1 }
                return nil
            }, sleep: sleep
        ))
    }

    /// They hold the keys and say it, and the task goes on once it is done. As in the app, it is done with hands of its own.
    func says(_ command: HandCommand, countsAs deed: Person.Deed) async throws -> HandsOutcome {
        tools.rest.isOn = true
        defer { tools.rest.isOn = false }
        try await Task.sleep(for: .milliseconds(100))
        try await tools.rest.isAtRest()
        let (reader, hands) = Self.hands(on: mac, apps: nil, InputRunner.exactSleep)
        let own = OwnSteps(tools: HandsTools(
            listing: reader, hands: hands, settling: ScreenSettler(events: MacEvents(mac: mac)), watcher: MacWatcher(), poster: mac, person: mac.person
        ), stage: MacStage())
        return try await FakeMac.$hands.withValue(1) {
            try await own.run(on: [FakeMac.screen], asksBeforeRisky: true, onAct: { [tools] in tools.didForThem(deed) }) { _ in [HandStep(command, isSafe: true)] }
        }
    }

    func run(_ request: String) async throws -> HandsOutcome {
        try await loop.run(request, pictures: NoCamera.pictures)
    }

    /// Waits until it is so. Fails the test instead of hanging.
    func waitUntil(_ what: String, file: StaticString = #filePath, line: UInt = #line, _ isSo: () -> Bool) async {
        let deadline = ContinuousClock.now + .seconds(5)
        while !isSo() {
            guard ContinuousClock.now < deadline else { return XCTFail("Never happened: \(what)", file: file, line: line) }
            await Task.yield()
        }
    }
}
