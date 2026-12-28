import WispVisuals

/// The movement of one board the way its card shows it: a `Playback` with a speed, held while the pointer rests on the picture, and as
/// still pictures one after the other where nothing may move. A pure value. All times are those of the clock on the wall.
struct Show: Equatable, Sendable {
    /// Seconds in which what is on the paper makes way for the first places of what moves. It never winds back.
    static let fade = 0.12
    /// How long each still picture stays when nothing may move.
    static let glance = 1.6

    private(set) var playback: Playback
    private(set) var isHeld = false
    private var clock = PaceClock()
    /// The times of the still pictures. Nil when it moves.
    private let pictures: [Double]?
    private let starts: [Double]

    /// `isStill` shows `Reel.keyTimes` one after the other.
    init(_ reel: Reel, isStill: Bool = false) {
        let pictures = isStill && reel.length > 0 ? reel.keyTimes : nil
        self.pictures = pictures
        starts = reel.beats.map(\.start)
        playback = pictures.map { Playback(length: Self.glance * Double($0.count - 1)) } ?? Playback(reel)
    }

    var phase: Playback.Phase { playback.phase }
    /// Whether anything but the finished picture is on the paper.
    var isOpen: Bool { phase != .still }
    var isRunning: Bool { phase == .running }
    /// Whether it goes on by itself: it runs, waits for the voice, or is only held.
    var isUnderWay: Bool { phase == .running || phase == .waiting || isHeld }
    /// Whether it needs a new picture for every frame. Still pictures only need one now and then.
    var needsFrames: Bool { isRunning && pictures == nil }
    var speed: Speed { clock.speed }

    // MARK: - What to show

    /// The time of the reel at this moment.
    func time(at wall: Double) -> Double {
        let time = playback.time(at: clock.time(at: wall))
        guard let pictures else { return time }
        return pictures[min(Int(time / Self.glance + 1e-6), pictures.count - 1)]
    }

    /// The time whose words go with it. A still picture says what comes next, because the last one is the finished picture.
    func captionTime(at wall: Double) -> Double {
        let time = time(at: wall)
        return pictures == nil ? time : starts.sorted().first { $0 >= time - 1e-6 } ?? time
    }

    /// How much of it is done, from 0 to 1.
    func part(at wall: Double) -> Double {
        playback.length > 0 ? playback.time(at: clock.time(at: wall)) / playback.length : 1
    }

    /// The parts at which something new begins, for the marks on the scrubber.
    var ticks: [Double] {
        if let pictures { return (1 ..< max(pictures.count - 1, 1)).map { Double($0) / Double(pictures.count - 1) } }
        return Array(Set(starts.filter { $0 > 0.01 }.map { $0 / playback.length })).sorted()
    }

    /// Seconds until the next still picture. Nil when it moves or rests.
    func untilNextPicture(at wall: Double) -> Double? {
        guard isRunning, pictures != nil else { return nil }
        let time = playback.time(at: clock.time(at: wall))
        return ((time / Self.glance + 1e-6).rounded(.down) + 1) * Self.glance / speed.rawValue - time / speed.rawValue
    }

    /// Seconds until it is over if nobody touches it, for the case that no frame ever comes.
    func untilEnd(at wall: Double) -> Double { (1 - part(at: wall)) * playback.length / speed.rawValue }

    // MARK: - What happens. Each returns the next state.

    /// Whether playing begins at the start, and the finished picture is what is there now.
    var startsOver: Bool { !isOpen || playback.time(at: 0) >= playback.length }

    /// By itself, from the start and in time with the voice. Call it once the words before the first step were said.
    func begun(at wall: Double, along voice: VoicePlace) -> Show { with(playback.playing(at: clock.time(at: wall + Self.fade), along: voice)) }

    /// From the start, or from where it was paused. What starts from the finished picture waits until that has made way.
    func played(at wall: Double, along voice: VoicePlace) -> Show {
        startsOver ? with(playback.playing(at: clock.time(at: wall + Self.fade))) : with(playback.playing(at: clock.time(at: wall), along: voice))
    }

    func paused(at wall: Double) -> Show { with(playback.paused(at: clock.time(at: wall))) }

    /// Only what moves can be held. It goes on by itself, so it is no pause.
    func held(at wall: Double) -> Show {
        guard isRunning else { return self }
        var next = paused(at: wall)
        next.isHeld = true
        return next
    }

    func letGo(at wall: Double, along voice: VoicePlace) -> Show { isHeld ? played(at: wall, along: voice) : self }

    /// Scrubbing. Close to where something begins, it goes right there, and between two still pictures there is nothing to see.
    func sought(to part: Double) -> Show {
        let places = pictures == nil ? ticks.filter { abs($0 - part) < 0.02 } : [0] + ticks + [1]
        let place = places.min { abs($0 - part) < abs($1 - part) } ?? part
        return with(playback.seeking(to: place * playback.length))
    }

    /// The finished picture, at once.
    func closed() -> Show { with(playback.stopped()) }

    func going(_ speed: Speed, at wall: Double) -> Show {
        var next = self
        next.clock = clock.going(speed, from: wall)
        return next
    }

    /// The same place in a reel that has more on it now.
    func continuing(in reel: Reel, at wall: Double) -> Show {
        var next = Show(reel, isStill: pictures != nil)
        next.clock = clock
        // Still pictures are only shown when somebody asks, and then all steps are there.
        guard pictures == nil else { return next }
        (next.playback, next.isHeld) = (playback.continuing(in: reel, at: clock.time(at: wall)), isHeld)
        return next
    }

    /// Call it for every frame, and when the voice has said more.
    func advanced(to wall: Double, along voice: VoicePlace) -> Show {
        var next = self
        next.playback = playback.advanced(to: clock.time(at: wall), voice: voice)
        return next
    }

    private func with(_ playback: Playback) -> Show {
        var next = self
        (next.playback, next.isHeld) = (playback, false)
        return next
    }
}
