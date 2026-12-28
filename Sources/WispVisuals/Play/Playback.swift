import Foundation

/// Where the play of one stage is. A pure value without a clock: whoever shows it asks for the position at a time, and only needs a
/// clock while `isRunning`.
///
///     still ──play──▶ running ⇄ waiting (for the voice)
///       ▲               │  ▲
///       └──end, stop────┘  └── play ── paused ◀── pause, seek
///
/// `still` is always the finished picture. Playing never loops: it ends there by itself.
public struct Playback: Equatable, Sendable {
    public enum Phase: Equatable, Sendable { case still, running, waiting, paused }

    /// A step that starts no earlier than the words before it have been said.
    struct Hold: Equatable, Sendable {
        let time: Double
        let cue: VoicePlace
    }

    public let length: Double
    public private(set) var phase = Phase.still
    /// Whether it has come to its end at least once, so that the button says "Play again".
    public private(set) var hasPlayed = false

    private let holds: [Hold]
    /// Where the steps start and end, to find the same place again when more of them arrive.
    private let marks: [Double]
    /// Only the first play goes along with the voice. After that the words have been said.
    private var followsVoice = false
    private var position: Double
    /// When `position` was true, on the clock of the caller.
    private var since: TimeInterval = 0

    public init(_ reel: Reel) {
        self.init(
            length: reel.length, marks: [0] + reel.beats.flatMap { [$0.start, $0.end] },
            holds: reel.beats.filter { !$0.step.isTogether && $0.step.cue > .start }.map { Hold(time: $0.start, cue: $0.step.cue) }
        )
    }

    /// For a picture that moves in one go and waits for no words, such as Wisp's plane.
    public init(length: Double) { self.init(length: length, marks: [0, length], holds: []) }

    private init(length: Double, marks: [Double], holds: [Hold]) {
        (self.length, position, self.marks, self.holds) = (length, length, marks, holds)
    }

    /// Whether the picture changes by itself right now. A clock is needed for exactly as long.
    public var isRunning: Bool { phase == .running }

    /// The time of the reel to show. `Reel.frame(at:)` turns it into a picture.
    public func time(at now: TimeInterval) -> Double {
        // Until the voice gets to the first step there is nothing to see yet but the finished picture.
        phase == .waiting && position == 0 ? length : place(at: now)
    }

    private func place(at now: TimeInterval) -> Double { phase == .running ? min(length, position + max(0, now - since)) : position }

    // MARK: - What the user and the answer do. Each returns the next state.

    /// From the start, or from where it was paused. `voice` is only for the one time that it plays by itself during an answer.
    public func playing(at now: TimeInterval, along voice: VoicePlace? = nil) -> Playback {
        guard length > 0 else { return self }
        var next = self
        let isResumed = phase == .paused && position < length
        next.position = isResumed ? position : 0
        next.followsVoice = isResumed ? followsVoice : voice != nil
        (next.phase, next.since) = (.running, now)
        return next.advanced(to: now, voice: voice ?? .end)
    }

    /// The same place in a reel that got more steps while it played. One that was through goes on with the new ones.
    public func continuing(in reel: Reel, at now: TimeInterval) -> Playback {
        var next = Playback(reel)
        guard phase != .still || hasPlayed else { return next }
        (next.followsVoice, next.hasPlayed, next.since) = (followsVoice || phase == .still, hasPlayed, now)
        let place = phase == .still ? length : place(at: now)
        let index = marks.lastIndex { $0 <= place } ?? 0
        guard index < next.marks.count, next.length > 0 else { return next }
        let (start, end) = (marks[index], index + 1 < marks.count ? marks[index + 1] : length)
        let nextEnd = index + 1 < next.marks.count ? next.marks[index + 1] : next.length
        let part = end > start ? min(1, (place - start) / (end - start)) : 0
        next.position = next.marks[index] + (nextEnd - next.marks[index]) * part
        next.phase = phase == .still ? .running : phase
        return next
    }

    public func paused(at now: TimeInterval) -> Playback {
        guard phase == .running || phase == .waiting else { return self }
        return resting(at: place(at: now))
    }

    /// Scrubbing. It stays where it is let go, and playing goes on from there without waiting for words.
    public func seeking(to time: Double) -> Playback {
        var next = resting(at: max(0, min(length, time)))
        next.followsVoice = false
        return next
    }

    /// To the finished picture, for a click, Escape, a new question or another stage that starts.
    public func stopped() -> Playback {
        var next = self
        (next.phase, next.position, next.followsVoice) = (.still, length, false)
        next.hasPlayed = hasPlayed || phase != .still
        return next
    }

    /// Call this for every frame while it runs, and whenever the voice gets to a new word while it waits. `voice` is `VoicePlace.end`
    /// when nobody speaks any more.
    public func advanced(to now: TimeInterval, voice: VoicePlace) -> Playback {
        guard phase == .running || phase == .waiting else { return self }
        let time = place(at: now)
        if followsVoice, let hold = holds.first(where: { $0.time >= position && $0.time <= time && $0.cue > voice }) {
            var next = resting(at: hold.time)
            next.phase = .waiting
            return next
        }
        if time >= length { return stopped() }
        guard phase == .waiting else { return self }
        var next = self
        (next.phase, next.since) = (.running, now)
        return next
    }

    private func resting(at time: Double) -> Playback {
        var next = self
        (next.phase, next.position) = (.paused, time)
        return next
    }
}
