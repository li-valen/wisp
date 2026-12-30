import Combine
import Foundation
import WispCore
import WispHandsCore

/// What is known while somebody talks to Wisp without holding a key. `AppState+HandsFree.swift` does what follows from it.
@MainActor
final class HandsFree: ObservableObject {
    typealias Instant = ContinuousClock.Instant

    struct Timing {
        /// How often it looks whether something has to happen.
        var poll: Duration = .milliseconds(50)
        /// The room still sounds a little when Wisp's own voice is over.
        var echo: Duration = .milliseconds(300)
        /// Nobody has said anything to Wisp for so long, so it ends by itself.
        var silence: Duration = .seconds(45)
        /// So long after a sound its first word is here at the latest.
        var wordsBehind: Duration = .milliseconds(800)
        /// A bit more, if there is something to be heard right then.
        var lastWord: Duration = .seconds(3)
        /// Whoever goes on after a question went out and before its answer has only paused for thought, or wants to put it right.
        var secondThought: Duration = .seconds(60)
        /// Somebody has talked over Wisp, and so long nothing more was heard. And at most.
        var wordless: Duration = .milliseconds(1_200), longestBreak: Duration = .seconds(5)
        /// No sound at all comes from the microphone.
        var gone: Duration = .seconds(4)
        /// Nobody asks for so long without a pause. That is a film, or people who talk to each other.
        var longest: Duration = .seconds(45)
        /// All of the sound since the ear opened is read again and again, so it begins anew now and then while nobody talks.
        var stretch: Duration = .seconds(25)
        /// After a click on the microphone in the panel: so long without a new word, and they have forgotten it.
        var forgotten: Duration = .seconds(180)
    }

    /// How much softer than the person somebody may be, on the scale of the meter: some 10 dB, as from the other end of a room.
    static let farther = 0.25
    /// So long before somebody was noticed they may have begun: over loud loudspeakers only a louder syllable stands out.
    static let lead: Duration = .milliseconds(800)
    /// Its own voice has died away in the room so long after it fell silent, and a voice after that is somebody's.
    static let fades: Duration = .milliseconds(200), clearly: Duration = .milliseconds(150)
    /// So many times it fell silent for nothing in one answer, and it no longer does.
    static let mostMistakes = 3
    /// So many words at least make a request that goes out early, and so often in one sentence.
    static let wholeFrom = 4, mostCuts = 2
    /// So long at most the hands wait because somebody still talks.
    static let longestDoubt: Duration = .seconds(3)
    /// So many endless talks, and it stops listening.
    static let mostEndless = 2

    var timing = Timing()
    /// Whether the microphone is open for whoever begins to talk. The ring around the ember goes by it, so it is never open without that.
    @Published var isEarOpen = false
    var loop: Task<Void, Never>?
    /// Ends a talk that a click has begun and nobody goes on with, and when its last word came.
    var forgotten: Task<Void, Never>?, wordAt = Instant.now
    /// Opens the panel, unless a third tap comes.
    var panelComes: Task<Void, Never>?
    /// The keys went down while the panel still waited for a third tap.
    var isThirdAwaited = false
    /// What is being said, also before it is certain that it is for Wisp.
    var turn = SpokenTurn()
    /// The words that were looked at last, and whether they are a command that needs no more of them.
    var known = (words: "", isWhole: false)
    var openedAt = Instant.now, soundAt = Instant.now, silentSince = Instant.now
    /// When Wisp's own voice was last heard. Nil once that does not matter any more.
    var spokeAt: Instant?
    /// The last question, until an answer to it is heard, and when it went out.
    var unanswered: (text: String, at: Instant)?
    /// How loud the person is.
    var loudness: Double?
    /// How loud the room is. It is the same one the next time, or learnt within a second.
    var room = RoomLevel()
    /// What they have talked or typed while it was certain that they meant it. In memory only.
    var languages: [Locale] = []
    /// The words that were judged last, so the log has one line for each.
    var judged = ""
    var endless = 0
    /// The commands that were done while they talked, and what still does them.
    var live = LiveCommands(), deeds: Task<Void, Never>?
    /// How often this sentence went out before it was over, and when it is certain that it was.
    var cuts = 0, certainAt: Instant?
    /// A word that stands out of everything around, while Wisp works.
    var word = LoudWord()
    /// A task went on when it looked around last.
    var wasWorking = false
    /// When it last did.
    var workedUntil: Instant?
    /// Whether it listened when the shortcut went down.
    var wasListening = false
    /// When the third tap began.
    var tapBegan: Instant?
    /// When the last question went out. What is said right after it belongs to the next one.
    var wentOutAt: Instant?

    /// Somebody talks over Wisp, which is silent since then, but for a task. With what it was just saying.
    struct BreakIn { let at: Instant, words: String, isSilent: Bool }
    var breakIn: BreakIn? { didSet { if let breakIn { lastBreakIn = breakIn } } }
    private(set) var lastBreakIn: BreakIn?
    /// How often there was nobody after all since the last question.
    var mistakes = 0
    var isDeaf: Bool { mistakes >= Self.mostMistakes }

    /// What the slip shows, and its window.
    let board = ListeningBoard()
    var window: ListeningWindow?
    var hasGreeted = false

    /// It begins, and nothing of the last time counts.
    func begins() {
        (turn, silentSince, spokeAt, unanswered, loudness, endless, wasListening) = (SpokenTurn(), .now, nil, nil, nil, 0, false)
        (breakIn, lastBreakIn, mistakes, wentOutAt, hasGreeted) = (nil, nil, 0, nil, false)
        (wasWorking, workedUntil) = (false, nil)
        (live, deeds, cuts, certainAt) = (LiveCommands(), nil, 0, nil)
    }

    func earOpens(from start: Instant) { (isEarOpen, turn, openedAt, soundAt) = (true, SpokenTurn(), start, .now) }

    /// Only what somebody asks with the keys down, or types.
    func learnsLanguage(of words: String, own: Locale) {
        let found = SpokenLanguage.locale(of: words, user: own)
        if !languages.contains(where: { SpokenLanguage.isSameLanguage($0, found) }) { languages += [found] }
    }

    /// Somebody at the other end of the room, or a film.
    func isFarAway(_ loudness: Double?) -> Bool {
        guard let own = self.loudness, let loudness else { return false }
        return loudness < own - Self.farther
    }

    /// Somebody leans back in the middle of a talk.
    func learns(_ loudness: Double?) { if let loudness { self.loudness = self.loudness.map { $0 * 0.6 + loudness * 0.4 } ?? loudness } }
}
