import WispCanvas
import WispVisuals

/// What one frame of a film shows. Two that are equal are the same picture.
struct FilmMoment: Equatable, Sendable {
    /// What the voice points at, and how strongly it is marked.
    struct Focus: Equatable, Sendable {
        let id: String
        let strength: Double
    }

    /// The time of the play.
    let time: Double
    /// How much of the finished picture still lies over it.
    var finished = 0.0
    var focus: Focus?
}

/// All frames of a film before any of them is drawn. A pure value.
///
/// A silent film rests, plays and rests. One with a voice goes the way of the board on the screen, by the same `Playback`: the finished picture is there
/// first, each step waits for its words, and it ends when the voice and the movement are both done.
struct FilmTimeline: Sendable {
    /// Silence before the first word. As on the board, the finished picture is seen for half a second before anything moves.
    static let lead = 0.5
    /// As on the board: how long the finished picture takes to give way to the first moment of the play.
    private static let fade = 0.12
    /// How long the highlighter takes to come and to go.
    private static let marking = 0.2

    let framesPerSecond: Int
    let moments: [FilmMoment]

    var seconds: Double { Double(moments.count) / Double(framesPerSecond) }

    init(_ order: VideoOrder, saying narration: Narration? = nil) {
        framesPerSecond = max(1, order.framesPerSecond)
        let rate = Double(framesPerSecond)
        moments = narration.map { Self.following($0, order, rate) } ?? Self.silent(order, rate)
    }

    private static func silent(_ order: VideoOrder, _ rate: Double) -> [FilmMoment] {
        let (length, rest) = (order.picture.length, Int((max(0, order.rest) * rate).rounded()))
        // In whole frames, or rounding would leave the picture a hair before its end.
        let moving = Int((length * rate).rounded(.up))
        return (0 ... rest * 2 + moving).map { FilmMoment(time: max(0, min(length, Double($0 - rest) / rate))) }
    }

    private static func following(_ narration: Narration, _ order: VideoOrder, _ rate: Double) -> [FilmMoment] {
        let (length, rest) = (order.picture.length, max(marking, order.rest))
        var playback = (order.reel.map(Playback.init) ?? Playback(length: length)).playing(at: 0, along: .start)
        var (marker, moments) = (Marker(order.reel?.stage), [FilmMoment]())
        var (began, ended): (Double?, Double?)
        while true {
            let now = Double(moments.count) / rate - lead
            guard now >= 0 else {
                moments.append(FilmMoment(time: length))
                continue
            }
            let voice = narration.place(at: now)
            (playback, marker) = (playback.advanced(to: now, voice: voice), marker.at(now, voice))
            if playback.isRunning, began == nil { began = now }
            if playback.phase == .still, now >= narration.length, ended == nil { ended = now }
            if let ended, now >= ended + rest { return moments }
            let finished = playback.phase == .still ? 0 : began.map { max(0, 1 - (now - $0) / fade) } ?? 0
            moments.append(FilmMoment(time: playback.time(at: now), finished: finished, focus: marker.focus))
        }
    }

    /// What is marked right now. The next thing is only marked when the last one has faded.
    private struct Marker {
        private let stage: Stage?
        private var (id, strength, last) = (String?.none, 0.0, 0.0)

        init(_ stage: Stage?) { self.stage = stage }

        var focus: FilmMoment.Focus? { id.flatMap { strength > 0 ? FilmMoment.Focus(id: $0, strength: strength) : nil } }

        func at(_ now: Double, _ voice: VoicePlace) -> Marker {
            // When the voice is done it points at nothing.
            let wanted = voice == .end ? nil : stage?.focused(at: voice)
            let step = (now - last) / marking
            var next = self
            next.last = now
            if id == wanted || strength <= 0 {
                next.id = wanted
                next.strength = wanted == nil ? 0 : min(1, (id == wanted ? strength : 0) + step)
            } else {
                next.strength = max(0, strength - step)
            }
            return next
        }
    }
}
