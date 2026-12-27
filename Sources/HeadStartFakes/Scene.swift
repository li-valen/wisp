import HeadStartCore

/// One made-up hold, played through the real `HeadStart` with a made-up Mac, Claude and clock. Every time that comes out of it
/// is simulated.
public struct Scene: Sendable {
    /// What the times are based on. None of them is measured here.
    public enum Assumed {
        /// Between two words of live transcript.
        public static let word: Duration = .milliseconds(300)
        /// From letting go of the keys to the final transcript.
        public static let transcript: Duration = .milliseconds(300)
        /// From a request to its first text.
        public static let firstText: Duration = .milliseconds(760)
        public static let look: Duration = .milliseconds(150)
        public static let launch: Duration = .milliseconds(900), activation: Duration = .milliseconds(200)
        public static let charactersPerSecond = 320.0
        /// One picture of a 16:10 display, the system prompts of Wisp and its hands, a list of 2,000 characters and a question.
        public static let inputTokens = TokenEstimate.picture(width: 1596, height: 1036)
            + TokenEstimate.text(String(repeating: "x", count: 3900 + 1800 + 2000 + 60))
    }

    /// When things happened, counted from letting go of the keys.
    public struct Result: Sendable {
        public var firstText: Duration?
        /// The first sentence is complete, so the voice can start.
        public var firstSentence: Duration?
        /// An app comes to the front, or the first "@do" line is complete.
        public var firstAction: Duration?
        public var requests: [String] = []
        public var record = GuessRecord()
        public var usedGuess = false
        public var spoken = ""
    }

    /// Live transcripts one after the other, each with the pause before it.
    public struct Line: Sendable {
        let pause: Duration
        let text: String
        let isReplacing: Bool

        /// Goes on with these words, a word at a time.
        public static func says(_ text: String, after pause: Duration = Assumed.word) -> Line {
            Line(pause: pause, text: text, isReplacing: false)
        }
    }

    public let name: String
    public let lines: [Line]
    /// From the last live word to letting go of the keys.
    public let linger: Duration
    /// Nil if it is what the live transcript said.
    public let final: String?
    public let reply: String
    public let apps: [AppName]
    /// The first request fails, as with a connection that breaks.
    public let isFirstRequestLost: Bool

    public init(
        _ name: String, lines: [Line], linger: Duration, final: String? = nil, reply: String, apps: [AppName] = [],
        isFirstRequestLost: Bool = false
    ) {
        self.name = name
        self.lines = lines
        self.linger = linger
        self.final = final
        self.reply = reply
        self.apps = apps
        self.isFirstRequestLost = isFirstRequestLost
    }

    private struct Lost: Error {}

    @MainActor
    public func play(isOn: Bool) async throws -> Result {
        let clock = VirtualClock()
        var requests = 0
        let work = ScriptedWork(clock: clock) { [reply, isFirstRequestLost] _ in
            requests += 1
            if isFirstRequestLost, requests == 1 { return .failing(Lost(), after: .milliseconds(100)) }
            return ScriptedWork.Reply(reply, firstText: Assumed.firstText, charactersPerSecond: Assumed.charactersPerSecond)
        }
        (work.apps, work.lookTime, work.inputTokens) = (apps, Assumed.look, Assumed.inputTokens)
        work.openTime = apps.allSatisfy(\.isRunning) ? Assumed.activation : Assumed.launch
        let headStart = HeadStart(work: work, clock: clock, settings: HeadStartSettings(isOn: isOn))
        headStart.pressed()
        let said = await talk(to: headStart, clock: clock)
        let releasedAt = clock.now + linger
        await clock.run(until: releasedAt)
        headStart.released()
        await clock.run(until: releasedAt + Assumed.transcript)
        let reader = Reader(clock: clock, releasedAt: releasedAt)
        let answering = Task { try await answer(final ?? said, headStart, work, reader) }
        await clock.run(until: clock.now + .seconds(20))
        try await answering.value

        var result = reader.result
        (result.requests, result.record) = (work.asked, headStart.record)
        let opened = work.moment { if case .opened = $0 { return true } else { return false } }
        // The app is on its way as soon as it is told to come.
        let opening = opened.map { $0 - work.openTime - releasedAt }
        result.firstAction = [opening, result.firstAction].compactMap { $0 }.min()
        return result
    }

    @MainActor
    private func talk(to headStart: HeadStart<ScriptedWork>, clock: VirtualClock) async -> String {
        var said = ""
        for line in lines {
            for (index, word) in line.text.split(separator: " ").enumerated() {
                await clock.run(until: clock.now + (index == 0 ? line.pause : Assumed.word))
                said += (said.isEmpty ? "" : " ") + word
                headStart.heard(said)
            }
        }
        return said
    }

    @MainActor
    private func answer(
        _ final: String, _ headStart: HeadStart<ScriptedWork>, _ work: ScriptedWork, _ reader: Reader
    ) async throws {
        switch try await headStart.settle(on: final) {
        case .early(let guess):
            reader.result.usedGuess = true
            guess.reply.release { if case .text(let text) = $0 { reader.read(text) } }
        case .fresh(let look):
            try await work.ask(final, with: look) { if case .text(let text) = $0 { reader.read(text) } }
        }
    }
}

/// Reads a reply as the voice and the hands would, and notes when each could start.
@MainActor
private final class Reader {
    var result = Scene.Result()
    private let clock: VirtualClock
    private let releasedAt: Moment

    init(clock: VirtualClock, releasedAt: Moment) {
        self.clock = clock
        self.releasedAt = releasedAt
    }

    func read(_ text: String) {
        result.spoken += text
        let now = clock.now - releasedAt
        result.firstText = result.firstText ?? now
        let lines = result.spoken.split(separator: "\n", omittingEmptySubsequences: false).dropLast()
        if lines.contains(where: { !$0.isEmpty && !$0.hasPrefix("@do ") }) { result.firstSentence = result.firstSentence ?? now }
        if lines.contains(where: { $0.hasPrefix("@do ") }) { result.firstAction = result.firstAction ?? now }
    }
}
