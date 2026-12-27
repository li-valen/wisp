import HeadStartCore

/// One made-up hold, played through the real `HeadStart` with a made-up Mac, Claude and clock. Every time that comes out of it
/// is simulated.
public struct Scene: Sendable {
    /// What the times are based on. None of them is measured here.
    public enum Assumed {
        /// Between two words of live transcript.
        public static let word: Duration = .milliseconds(300)
        /// From a sound to its text.
        public static let recognizer: Duration = .milliseconds(200)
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

    /// Words said in one go, after a pause.
    public struct Line: Sendable {
        let pause: Duration
        let text: String

        public static func says(_ text: String, after pause: Duration = Assumed.word) -> Line {
            Line(pause: pause, text: text)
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
    /// The connection breaks while the user talks, and works again after that.
    public let isConnectionLost: Bool

    public init(
        _ name: String, lines: [Line], linger: Duration, final: String? = nil, reply: String, apps: [AppName] = [],
        isConnectionLost: Bool = false
    ) {
        self.name = name
        self.lines = lines
        self.linger = linger
        self.final = final
        self.reply = reply
        self.apps = apps
        self.isConnectionLost = isConnectionLost
    }

    private struct Lost: Error {}

    @MainActor
    public func play(isOn: Bool, hearsVoice: Bool = true) async throws -> Result {
        let clock = VirtualClock()
        var isTalking = true
        let work = ScriptedWork(clock: clock) { [reply, isConnectionLost] _ in
            if isConnectionLost, isTalking { return .failing(Lost(), after: .milliseconds(100)) }
            return ScriptedWork.Reply(reply, firstText: Assumed.firstText, charactersPerSecond: Assumed.charactersPerSecond)
        }
        (work.apps, work.lookTime, work.inputTokens) = (apps, Assumed.look, Assumed.inputTokens)
        work.openTime = apps.allSatisfy(\.isRunning) ? Assumed.activation : Assumed.launch
        let headStart = HeadStart(work: work, clock: clock)
        headStart.isOn = isOn
        headStart.pressed()
        let said = await talk(to: headStart, clock: clock, hearsVoice: hearsVoice)
        let releasedAt = clock.now + linger
        await clock.run(until: releasedAt)
        isTalking = false
        // The app takes this one in any case, with a head start and without.
        let atRelease = Task { try await work.look() }
        headStart.released { try await atRelease.value }
        await clock.run(until: releasedAt + Assumed.transcript)
        let reader = Reader(clock: clock, releasedAt: releasedAt)
        let answering = Task { try await answer(final ?? said, headStart, work, atRelease, reader) }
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
    private func talk(to headStart: HeadStart<ScriptedWork>, clock: VirtualClock, hearsVoice: Bool) async -> String {
        var said = ""
        for line in lines {
            let words = line.text.split(separator: " ")
            for (index, word) in words.enumerated() {
                let textAt = clock.now + (index == 0 ? line.pause : Assumed.word)
                // The sound of a line begins a word before its first text, and ends a little before its last.
                if hearsVoice, index == 0 {
                    await clock.run(until: textAt - Assumed.word)
                    headStart.voice(quietFor: nil)
                }
                if hearsVoice, index == words.count - 1 {
                    await clock.run(until: textAt - Assumed.recognizer)
                    headStart.voice(quietFor: .zero)
                }
                await clock.run(until: textAt)
                said += (said.isEmpty ? "" : " ") + word
                headStart.heard(said)
            }
        }
        return said
    }

    @MainActor
    private func answer(
        _ final: String, _ headStart: HeadStart<ScriptedWork>, _ work: ScriptedWork, _ atRelease: Task<ScriptedWork.Look, Error>,
        _ reader: Reader
    ) async throws {
        let settled = if let settled = try await headStart.settle(on: final) { settled } else {
            Settled<ScriptedWork>.fresh(try await atRelease.value)
        }
        switch settled {
        case .early(let guess):
            reader.result.usedGuess = true
            guess.reply.release { if case .text(let text) = $0 { reader.read(text) } }
        case .fresh(let look):
            try await work.ask(work.request(for: final, with: look, asOf: look)) { if case .text(let text) = $0 { reader.read(text) } }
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
