import CoreGraphics
import Foundation
import WispCanvas
import WispCore

// MARK: - Motion

/// A spot beside a target from which the ember's tip points at it, with its label on the far side.
struct Perch: Equatable {
    let center: CGPoint
    let rotation: Double
    let placement: BubblePlacement
    let label: String
    /// The place that it points at, which gets a small ring.
    var spot: CGPoint?
    var tint = MarkTint.coral
    /// What it draws from there. Then this is only where the pen begins.
    var job: PenJob?
    /// Right beside the line that it has just drawn.
    var isAfterDrawing = false
    /// It has set out before it was certain where exactly it is wanted, and waits here for that.
    private(set) var isEarly = false
    /// The label that the mark has there. Its own is empty then.
    private(set) var markLabel: CGRect?

    /// From the target to the companion's center, across and down. The target is the middle of a control, so the tip stops
    /// right below a line of text there and hides no letter of its name.
    static let offset = 20.0

    /// Lower right of the target, unless the screen ends there.
    init(target: CGPoint, label: String, screen: CGRect) {
        let isRight = target.x + Self.offset + CompanionMetrics.bubbleReach <= screen.maxX
        let isBelow = target.y - Self.offset - CompanionMetrics.auraRadius >= screen.minY
        let across = isRight ? 1.0 : -1.0
        let up = isBelow ? -1.0 : 1.0
        center = CGPoint(
            x: (target.x + across * Self.offset).rounded(), y: (target.y + up * Self.offset).rounded()
        )
        rotation = atan2(-across, -up)
        placement = BubblePlacement(beside: center, in: screen, side: isRight ? .right : .left)
        self.label = label
    }

    /// Where the pen of this mark begins, and where the companion rests once it is drawn.
    init(drawing job: PenJob) {
        self.init(center: PenHold.center(for: job.pen.nib(at: 0)), rotation: PenHold.rotation, job: job)
    }
    /// The same before it is certain.
    init(awaiting job: PenJob) {
        self.init(drawing: job)
        (self.job, isEarly) = (nil, true)
    }
    init(awaiting target: CGPoint, on screen: CGRect) {
        self.init(target: target, label: "", screen: screen)
        isEarly = true
    }
    init(resting job: PenJob) {
        self.init(center: job.rest, rotation: job.lean)
        (isAfterDrawing, markLabel) = (true, job.label)
    }

    private init(center: CGPoint, rotation: Double, job: PenJob? = nil) {
        (self.center, self.rotation, self.job) = (center, rotation, job)
        (label, placement) = ("", BubblePlacement(beside: center, in: CGRect(origin: center, size: .zero), side: .right))
    }
}

/// The companion as a pen: its tip is on the line, and the rest of it lower right, as in a hand.
enum PenHold {
    static let rotation = -0.66
    private static let reach = 13.0

    static func center(for nib: CGPoint) -> CGPoint { CGPoint(x: nib.x - sin(rotation) * reach, y: nib.y - cos(rotation) * reach) }
    static func nib(for center: CGPoint) -> CGPoint { CGPoint(x: center.x + sin(rotation) * reach, y: center.y + cos(rotation) * reach) }
}

/// Where the companion is and what carries it on. Every step returns a new value and touches no windows.
struct CompanionMotion: Equatable {
    enum Mode: Equatable {
        /// Keeping up with the pointer.
        case following
        /// On the way to a perch. `elapsed` is in seconds.
        case flying(FlightPath, to: Perch, elapsed: Double)
        /// Its tip follows the line of a mark.
        case drawing(PenJob, elapsed: Double)
        case perched(Perch)
        /// On the way back to the pointer, wherever that has moved to.
        case returning

        var isPerched: Bool { if case .perched = self { true } else { false } }
    }

    let mode: Mode
    let position: CGPoint
    /// Points per second.
    let velocity: CGVector
    /// Clockwise turn of the tip from straight up, in radians.
    let rotation: Double
    let opacity: Double

    private static let restingRotation = -0.35
    private static let homeOffset = 26.0
    private static let followResponse = 0.22
    private static let returnResponse = 0.5
    /// This close to the pointer, a returning companion is following again.
    private static let homeRange = 16.0
    private static let turnRate = 14.0
    /// Slower than this, the direction of travel says nothing.
    private static let headingSpeed = 80.0
    private static let fadeDuration = 0.14
    /// The hop from the end of a line to the place beside it, in seconds.
    static let hop = 0.2
    /// A flight to a mark, in seconds and points per second on top of that.
    private static let shortestFlight = 0.24, flightSpeed = 3500.0
    /// It is there already. In points, how far beside it a place is only a small turn away.
    private static let instant = 1.0 / 60, nearby = 24.0
    /// The last part of a flight, in which it takes the pose of a pen.
    private static let raising = 0.5
}

extension CompanionMotion {
    var isPerched: Bool { mode.isPerched }

    /// Whether it draws a mark, from the moment it sets out until it rests beside that. A place that it waits at is on the way.
    var isDrawing: Bool {
        switch mode {
        case .drawing: return true
        case let .flying(_, perch, _): return perch.job != nil || perch.isAfterDrawing || perch.isEarly
        case let .perched(perch): return perch.isEarly
        case .following, .returning: return false
        }
    }

    /// Whether it is about something on the screen, and not on its way to the pointer or beside it.
    var isAtWork: Bool {
        switch mode {
        case .perched, .drawing, .flying: return true
        case .following, .returning: return false
        }
    }

    static func resting(at home: CGPoint) -> CompanionMotion {
        CompanionMotion(mode: .following, position: home, velocity: .zero, rotation: restingRotation, opacity: 1)
    }

    /// The companion's place next to the pointer: lower right, or the opposite side where the screen ends.
    static func home(beside pointer: CGPoint, in screen: CGRect) -> CGPoint {
        let room = homeOffset + Double(CompanionMetrics.emberSize.height)
        let across = pointer.x + room <= screen.maxX ? homeOffset : -homeOffset
        let up = pointer.y - room >= screen.minY ? -homeOffset : homeOffset
        return CGPoint(x: (pointer.x + across).rounded(), y: (pointer.y + up).rounded())
    }

    /// - Parameter limit: The longest the flight may take, in seconds.
    func departing(for perch: Perch, within limit: Double = .infinity) -> CompanionMotion {
        with(mode: .flying(FlightPath(from: position, to: perch.center, within: limit), to: perch, elapsed: 0))
    }

    /// Sets out before it is certain where exactly it is wanted, and waits there. With reduced motion there is no way to go ahead on.
    func settingOut(for perch: Perch, within limit: Double, isMotionReduced: Bool) -> CompanionMotion {
        guard !isMotionReduced else { return self }
        if let next = goingOn(to: perch, within: limit) { return next.motion }
        let wait = min(limit, Self.time(for: position.gap(to: perch.center)))
        return with(mode: .flying(FlightPath(from: position, to: perch.center, within: wait), to: perch, elapsed: 0))
    }

    /// Goes on to a place if it has set out for it early, in as little time as that takes now. Only the end of its way changes with the place. Nil if it has not.
    private func goingOn(to perch: Perch, within limit: Double) -> (motion: CompanionMotion, wait: Double)? {
        let ahead: (place: CGPoint, left: Double)
        switch mode {
        case let .flying(path, early, elapsed) where early.isEarly: ahead = (early.center, max(path.duration - elapsed, Self.instant))
        case let .perched(early) where early.isEarly: ahead = (early.center, Self.instant)
        default: return nil
        }
        let detour = ahead.place.gap(to: perch.center)
        guard detour > 0 || mode.isPerched else {
            guard case let .flying(path, _, elapsed) = mode else { return nil }
            return (with(mode: .flying(path, to: perch, elapsed: elapsed)), ahead.left)
        }
        let wait = min(max(ahead.left, detour > 0 ? Self.time(forDetour: detour) : Self.instant), max(limit, Self.instant))
        return (with(mode: .flying(FlightPath(from: position, at: mode.isPerched ? .zero : velocity, to: perch.center, lasting: wait), to: perch, elapsed: 0)), wait)
    }

    private static func time(for way: Double) -> Double { shortestFlight + way / flightSpeed }
    /// A few points are only a small turn of the way.
    private static func time(forDetour way: Double) -> Double { way <= nearby ? hop / 2 : time(for: way) }

    /// Sets out to point at something. Also says how long it takes.
    func departing(toPoint perch: Perch, within limit: Double) -> (motion: CompanionMotion, wait: Double) {
        if let next = goingOn(to: perch, within: limit) { return next }
        let next = departing(for: perch, within: limit)
        return (next, FlightPath(from: position, to: perch.center, within: limit).duration)
    }

    /// Sets out to draw a mark. Also says how long it takes until the pen begins, in seconds.
    func departing(toDraw job: PenJob, isMotionReduced: Bool) -> (motion: CompanionMotion, wait: Double) {
        guard !isMotionReduced else { return (departing(for: Perch(resting: job)), 0) }
        let start = Perch(drawing: job)
        if let next = goingOn(to: start, within: job.limit) { return next }
        let wait = min(job.limit, Self.time(for: position.gap(to: start.center)))
        return (departing(for: start, within: wait), wait)
    }

    /// What it draws now is done in so many seconds. If it is not there yet, the line comes without it, and it goes to the end.
    func hurrying(within limit: Double) -> CompanionMotion {
        switch mode {
        case let .drawing(job, elapsed):
            let part = min(elapsed / job.pen.length, 1), rest = job.pen.length - elapsed
            guard rest > limit else { return self }
            let length = limit / (1 - part)
            return with(mode: .drawing(job.within(length), elapsed: part * length))
        case let .flying(_, perch, _):
            return perch.job.map { departing(for: Perch(resting: $0), within: limit) } ?? self
        case .following, .perched, .returning: return self
        }
    }

    func headingHome() -> CompanionMotion {
        mode == .following ? self : with(mode: .returning)
    }

    func isMoving(home: CGPoint) -> Bool {
        switch mode {
        case .following: return position != home || rotation != Self.restingRotation || opacity < 1
        case .perched(let perch): return rotation != perch.rotation || opacity < 1
        case .flying, .drawing, .returning: return true
        }
    }

    func advanced(by elapsed: Double, home: CGPoint, isMotionReduced: Bool) -> CompanionMotion {
        guard elapsed > 0 else { return self }
        if isMotionReduced { return faded(by: elapsed, home: home) }
        switch mode {
        case .following: return sprung(to: home, response: Self.followResponse, over: elapsed)
        case .returning: return sprung(to: home, response: Self.returnResponse, over: elapsed)
        case let .flying(path, perch, soFar): return flown(along: path, to: perch, soFar: soFar, over: elapsed)
        case let .drawing(job, soFar): return drawn(job, soFar: soFar, over: elapsed)
        case .perched(let perch):
            return with(rotation: turned(toward: perch.rotation, over: elapsed), opacity: brightened(over: elapsed))
        }
    }

    private func flown(
        along path: FlightPath, to perch: Perch, soFar: Double, over elapsed: Double
    ) -> CompanionMotion {
        let total = soFar + elapsed
        let hasLanded = total >= path.duration
        let progress = min(total / path.duration, 1)
        let next = path.point(at: progress)
        if let job = perch.job, hasLanded { return with(mode: .drawing(job, elapsed: 0)).drawn(job, soFar: 0, over: max(total - path.duration, 0.001)) }
        // On the hop from its line to the place beside it, it does not turn around.
        let isRaising = hasLanded || ((perch.job != nil || perch.isEarly) && progress > Self.raising) || perch.isAfterDrawing
        return CompanionMotion(
            mode: hasLanded ? .perched(perch) : .flying(path, to: perch, elapsed: total),
            position: hasLanded ? perch.center : next,
            velocity: hasLanded
                ? .zero : CGVector(dx: (next.x - position.x) / elapsed, dy: (next.y - position.y) / elapsed),
            // The path counts counterclockwise from the right, the tip clockwise from the top.
            rotation: turned(toward: isRaising ? perch.rotation : .pi / 2 - path.angle(at: progress), over: elapsed),
            opacity: brightened(over: elapsed)
        )
    }

    private func drawn(_ job: PenJob, soFar: Double, over elapsed: Double) -> CompanionMotion {
        let total = soFar + elapsed, isDone = total >= job.pen.length
        let next = PenHold.center(for: job.pen.nib(at: total / job.pen.length))
        let moved = CompanionMotion(
            mode: .drawing(job, elapsed: total), position: next, velocity: CGVector(dx: (next.x - position.x) / elapsed, dy: (next.y - position.y) / elapsed),
            rotation: turned(toward: PenHold.rotation, over: elapsed), opacity: brightened(over: elapsed)
        )
        return isDone ? moved.departing(for: Perch(resting: job), within: Self.hop) : moved
    }

    /// One step of a critically damped spring, solved exactly, so it is stable at any frame rate.
    private func sprung(to home: CGPoint, response: Double, over elapsed: Double) -> CompanionMotion {
        let stiffness = 2 * Double.pi / response
        let decay = exp(-stiffness * elapsed)
        func step(_ offset: Double, _ speed: Double) -> (offset: Double, speed: Double) {
            let push = (speed + stiffness * offset) * elapsed
            return ((offset + push) * decay, (speed - stiffness * push) * decay)
        }

        let x = step(position.x - home.x, velocity.dx)
        let y = step(position.y - home.y, velocity.dy)
        let distance = hypot(x.offset, y.offset)
        let speed = hypot(x.speed, y.speed)
        let hasArrived = distance < 0.3 && speed < 5
        let isReturning = mode == .returning && distance > Self.homeRange
        let isTraveling = isReturning && speed > Self.headingSpeed
        return CompanionMotion(
            mode: isReturning ? .returning : .following,
            position: hasArrived ? home : CGPoint(x: home.x + x.offset, y: home.y + y.offset),
            velocity: hasArrived ? .zero : CGVector(dx: x.speed, dy: y.speed),
            rotation: turned(toward: isTraveling ? atan2(x.speed, y.speed) : Self.restingRotation, over: elapsed),
            opacity: brightened(over: elapsed)
        )
    }

    /// Reduced motion: no travel. The companion fades out where it is and back in where it is going.
    private func faded(by elapsed: Double, home: CGPoint) -> CompanionMotion {
        let destination: CompanionMotion
        switch mode {
        case .following: return Self.resting(at: home).with(opacity: brightened(over: elapsed))
        case .perched(let perch): return with(rotation: perch.rotation, opacity: brightened(over: elapsed))
        case .returning: destination = Self.resting(at: home)
        case .flying(_, let perch, _): destination = Self.standing(on: perch.job.map(Perch.init(resting:)) ?? perch)
        case .drawing(let job, _): destination = Self.standing(on: Perch(resting: job))
        }
        let dimmed = opacity - elapsed / Self.fadeDuration
        return dimmed > 0 ? with(opacity: dimmed) : destination.with(opacity: 0)
    }

    private static func standing(on perch: Perch) -> CompanionMotion {
        CompanionMotion(mode: .perched(perch), position: perch.center, velocity: .zero, rotation: perch.rotation, opacity: 0)
    }

    private func brightened(over elapsed: Double) -> Double {
        min(opacity + elapsed / Self.fadeDuration, 1)
    }

    /// Turns the short way around, quickly at first, and ends exactly on `target`.
    private func turned(toward target: Double, over elapsed: Double) -> Double {
        let rest = (target - rotation).remainder(dividingBy: 2 * .pi)
        guard abs(rest) > 0.01 else { return target }
        return rotation + rest * (1 - exp(-Self.turnRate * elapsed))
    }

    func with(mode: Mode? = nil, rotation: Double? = nil, opacity: Double? = nil) -> CompanionMotion {
        CompanionMotion(
            mode: mode ?? self.mode, position: position, velocity: velocity,
            rotation: rotation ?? self.rotation, opacity: opacity ?? self.opacity
        )
    }
}

/// The companion rests beside a thing while Wisp talks about it, and stays alive: it floats up and down a little. Its shape never changes.
struct EmberSway: Equatable {
    private(set) var amount = 0.0
    private(set) var time = 0.0

    private static let rise = 1.6, lean = 0.06
    private static let periods = (rise: 2.3, lean: 3.1)
    /// How long it takes to begin and to end, in seconds.
    private static let settling = 0.5

    var isMoving: Bool { amount > 0 }
    var offset: Double { amount * Self.rise * sin(time / Self.periods.rise * 2 * .pi) }
    var turn: Double { amount * Self.lean * sin(time / Self.periods.lean * 2 * .pi) }

    func advanced(by elapsed: Double, isOn: Bool) -> EmberSway {
        var next = self
        next.amount = max(0, min(1, amount + (isOn ? 1 : -1) * elapsed / Self.settling))
        next.time = next.amount > 0 ? time + elapsed : 0
        return next
    }
}
