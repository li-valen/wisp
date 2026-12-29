import Combine
import Foundation
import WispCore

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
        var silence: Duration = .seconds(20)
        /// A bit more, if there is something to be heard right then.
        var lastWord: Duration = .seconds(3)
        /// Whoever goes on right after a question went out has only paused for thought.
        var secondThought: Duration = .seconds(2)
        /// No sound at all comes from the microphone.
        var gone: Duration = .seconds(4)
        /// Nobody asks for so long without a pause. That is a film, or people who talk to each other.
        var longest: Duration = .seconds(45)
        /// All of the sound since the ear opened is read again and again, so it begins anew now and then while nobody talks.
        var stretch: Duration = .seconds(25)
        /// After a click on the microphone in the panel: so long without a new word, and they have forgotten it.
        var forgotten: Duration = .seconds(180)
        /// How long two taps wait for a third one before the panel opens: where the shortcut is heard as it goes down, and where only the whole tap is.
        var thirdPress: Duration = .milliseconds(250), thirdTap: Duration = .milliseconds(350)
    }

    /// How much softer than the person somebody may be, on the scale of the meter: some 10 dB, as from the other end of a room.
    static let farther = 0.25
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
    /// Whether it listened when the shortcut went down.
    var wasListening = false

    /// It begins, and nothing of the last time counts.
    func begins() {
        (turn, silentSince, spokeAt, unanswered, loudness, endless, wasListening) = (SpokenTurn(), .now, nil, nil, nil, 0, false)
    }

    func earOpens() { (isEarOpen, turn, openedAt, soundAt) = (true, SpokenTurn(), .now, .now) }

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
