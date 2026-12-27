import SwiftUI
import WispCanvas

// MARK: - Ink over other apps

/// Strokes with a plum edge and a cream rim, like the marks Wisp draws on the screen. One of the three stands out on any
/// background, light, dark or busy.
struct CasedInk: Sendable {
    /// How much wider the layers under a stroke are.
    struct Casing: Sendable {
        let edge: CGFloat
        let rim: CGFloat

        static let regular = Casing(edge: 1.8, rim: 4)
        static let thin = Casing(edge: 1.4, rim: 3)
    }

    static let weight: CGFloat = 2.4

    let rim: Path
    let edge: Path
    let core: Path

    init(_ strokes: [PenStroke], casing: Casing = .regular) {
        func layer(_ extra: CGFloat) -> Path {
            strokes.reduce(into: Path()) { $0.addPath(Path($1.widened(by: extra).path)) }
        }
        (rim, edge, core) = (layer(casing.rim), layer(casing.edge), layer(0))
    }
}

private struct CasedInkView: View {
    let ink: CasedInk
    var color = Theme.coral

    var body: some View {
        ZStack {
            ink.rim.fill(Theme.cream)
            ink.edge.fill(Theme.plum)
            ink.core.fill(color)
        }
    }
}

/// Everything around the ember is drawn in a square with the companion at its center.
private enum Aura {
    static let side = CompanionMetrics.auraRadius * 2

    static func point(angle: Double, radius: Double) -> CGPoint {
        CGPoint(x: side / 2 + cos(angle) * radius, y: side / 2 + sin(angle) * radius)
    }

    /// Part of a circle, for the pen to follow.
    static func arc(from start: Double, to end: Double, radius: Double) -> [CGPoint] {
        let steps = 24
        return (0...steps).map { point(angle: start + (end - start) * Double($0) / Double(steps), radius: radius) }
    }

    /// Where a point goes when its distance from the center changes.
    static func spread(_ point: CGPoint, by change: (_ angle: Double) -> Double) -> CGPoint {
        let (x, y) = (point.x - side / 2, point.y - side / 2)
        return Self.point(angle: atan2(y, x), radius: hypot(x, y) + change(atan2(y, x)))
    }
}

private extension View {
    func auraFrame() -> some View { frame(width: Aura.side, height: Aura.side) }
}

/// Turns the clock into a repeating 0..<1 progress.
private enum Cycle {
    static let frameInterval = 1.0 / 60

    static func progress(at date: Date, period: Double) -> Double {
        date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: period) / period
    }
}

// MARK: - Ember

/// The teardrop with its lighter core, and the strokes it trails when it flies.
struct EmberView: View {
    let pose: CompanionModel.Pose
    let isPulsing: Bool
    let isDimmed: Bool

    private static let drawing = EmberDrawing(size: CompanionMetrics.emberSize, weight: 1.7, rimWidth: 1.5)
    /// The flame gone out.
    private static let ash = CanvasTheme.dark.softInk.color
    private static let pulsePeriod = 0.9
    private static let pulseDepth = 0.08

    var body: some View {
        TimelineView(.animation(minimumInterval: Cycle.frameInterval, paused: !isPulsing)) { context in
            ember.scaleEffect(isPulsing ? pulseScale(at: context.date) : 1)
        }
    }

    private var ember: some View {
        ZStack {
            if pose.stretch > FlightStrokes.leastStretch { FlightStrokes(stretch: pose.stretch) }
            EmberArt(drawing: Self.drawing, flame: isDimmed ? Self.ash : Theme.coral)
                .scaleEffect(x: 1 - pose.stretch / 2, y: 1 + pose.stretch)
        }
        .rotationEffect(.radians(pose.rotation))
    }

    private func pulseScale(at date: Date) -> Double {
        1 + Self.pulseDepth * sin(Cycle.progress(at: date, period: Self.pulsePeriod) * 2 * .pi)
    }
}

/// Three quick strokes behind a flying ember, longer the faster it goes.
struct FlightStrokes: View {
    static let leastStretch = 0.03

    let stretch: Double

    private static let fullStretch = 0.2
    /// Where the strokes are across the way of flight, and where they start and end behind the center.
    private static let places: [(across: Double, start: Double, end: Double)] = [(-6, 18.5, 27), (0.3, 20.5, 31), (6.2, 18.5, 26)]
    private static let strokes = places.enumerated().map { index, place in
        let pen = Pen(weight: 1.7, wobble: 0.3, entry: 1, exit: 0.1, taper: 9, detail: 4)
        let ends = [place.start, place.end].map { CGPoint(x: Aura.side / 2 + place.across, y: Aura.side / 2 + $0) }
        return PenStroke(along: ends, pen: pen, seed: "flight\(index)")
    }

    var body: some View {
        let speed = min((stretch - Self.leastStretch) / (Self.fullStretch - Self.leastStretch), 1)
        CasedInkView(ink: Self.ink(speed: speed))
            .auraFrame()
            .compositingGroup()
            .opacity(min(speed * 3, 1))
    }

    /// The strokes at a speed from 0 to 1. Short ones keep their thin ends, because the line is pushed together, not cut.
    static func ink(speed: Double) -> CasedInk {
        let reach = 0.45 + 0.55 * speed
        return CasedInk(zip(strokes, places).map { stroke, place in
            let start = Aura.side / 2 + place.start
            return stroke.moved { CGPoint(x: $0.x, y: start + ($0.y - start) * reach) }
        }, casing: .thin)
    }
}

// MARK: - Listening

/// A ring that grows and ripples with the voice. It redraws only when the level changes. Until the microphone is on it is
/// a circle of loose dabs without color, so nobody starts talking too early.
struct ListeningRing: View {
    let isReady: Bool
    let level: Double
    let isMotionReduced: Bool

    var body: some View {
        if isReady { ring } else { WaitingRing() }
    }

    /// The voice shows in the size and the weight of the line. The marker inside stays thin, because more of it turns brown
    /// on a dark app and tints the words below.
    private var ring: some View {
        let loudness = level.isFinite ? min(max(level, 0), 1) : 0
        let reach = isMotionReduced ? 0 : loudness
        let swell = loudness * (isMotionReduced ? VoiceRing.stillSwell : VoiceRing.swell)
        return ZStack {
            VoiceWash(loudness: reach).fill(Theme.coral.opacity(0.1))
            VoiceRing(loudness: reach, swell: swell, layer: .rim).fill(Theme.cream)
            VoiceRing(loudness: reach, swell: swell, layer: .edge).fill(Theme.plum)
            VoiceRing(loudness: reach, swell: swell, layer: .core).fill(Theme.coral)
        }
        .auraFrame()
        .animation(.easeOut(duration: 0.1), value: loudness)
    }
}

/// How far the voice pushes the ring outward.
enum VoiceReach {
    static let restingRadius = 19.0
    private static let growth = 6.6
    private static let ripple = 1.3

    /// Few and slow waves. More of them would flatten the sides of a ring this small and give it corners.
    static func reach(at angle: Double, loudness: Double) -> Double {
        // The waves turn as they grow, so a voice that rises and falls keeps the ring alive.
        let turn = loudness * 2.6
        return loudness * (growth + ripple * (0.65 * sin(3 * angle + turn) + 0.35 * sin(5 * angle - turn * 1.7)))
    }
}

/// One layer of the ring. The pen went around once; the voice only pushes that line outward.
struct VoiceRing: Shape {
    enum Layer: CaseIterable { case rim, edge, core }

    /// How much thicker a loud voice makes the line, and how much when the ring may not grow.
    static let swell = 0.9
    static let stillSwell = 2.6

    var loudness: Double
    /// How much thicker the line is than at rest.
    var swell = 0.0
    let layer: Layer

    var animatableData: AnimatablePair<Double, Double> {
        get { AnimatablePair(loudness, swell) }
        set { (loudness, swell) = (newValue.first, newValue.second) }
    }

    private static let layers: [Layer: PenStroke] = {
        let inset = Aura.side / 2 - VoiceReach.restingRadius
        let circle = CGPath(ellipseIn: CGRect(x: 0, y: 0, width: Aura.side, height: Aura.side).insetBy(dx: inset, dy: inset), transform: nil)
        let pen = Pen(weight: CasedInk.weight, wobble: 0.6, entry: 0.2, exit: 0.2, taper: 14, overshoot: 14, drift: 2.2, detail: 3)
        let line = PenStroke(around: circle, pen: pen, seed: "listening")
        let casing = CasedInk.Casing.regular
        return [.rim: line.widened(by: casing.rim), .edge: line.widened(by: casing.edge), .core: line]
    }()

    func path(in rect: CGRect) -> Path {
        guard let line = Self.layers[layer] else { return Path() }
        return Path(line.widened(by: swell).moved { point in Aura.spread(point) { VoiceReach.reach(at: $0, loudness: loudness) } }.path)
    }
}

/// The marker inside the ring, up to the middle of its line.
private struct VoiceWash: Shape {
    var loudness: Double

    private static let corners = 90

    var animatableData: Double {
        get { loudness }
        set { loudness = newValue }
    }

    func path(in rect: CGRect) -> Path {
        Path { path in
            path.addLines((0..<Self.corners).map { index in
                let angle = Double(index) / Double(Self.corners) * 2 * .pi
                return Aura.point(angle: angle, radius: VoiceReach.restingRadius + VoiceReach.reach(at: angle, loudness: loudness))
            })
            path.closeSubpath()
        }
    }
}

private struct WaitingRing: View {
    private static let dabs = 12
    private static let ink = CasedInk((0..<dabs).map { index in
        let angle = Double(index) / Double(dabs) * 2 * .pi
        let pen = Pen(weight: 0.9, wobble: 0.2, entry: 0.8, exit: 0.6, taper: 2, detail: 4)
        return PenStroke(along: Aura.arc(from: angle, to: angle + 0.16, radius: VoiceReach.restingRadius), pen: pen, seed: "wait\(index)")
    })

    var body: some View {
        CasedInkView(ink: Self.ink, color: Theme.plum).auraFrame()
    }
}

// MARK: - Thinking

/// Three dabs of marker chasing each other around the ember. With reduced motion they stay put and light up in turn.
struct ThinkingOrbit: View {
    let isMotionReduced: Bool

    private static let period = 1.5
    private static let stepInterval = 0.5

    var body: some View {
        if isMotionReduced {
            TimelineView(.periodic(from: .now, by: Self.stepInterval)) { context in
                let step = Int(context.date.timeIntervalSinceReferenceDate / Self.stepInterval) % ThinkingDabs.count
                ThinkingDabs(turn: 0, lit: step).animation(.easeInOut(duration: 0.3), value: step)
            }
        } else {
            TimelineView(.animation(minimumInterval: Cycle.frameInterval)) { context in
                ThinkingDabs(turn: Cycle.progress(at: context.date, period: Self.period))
            }
        }
    }
}

struct ThinkingDabs: View {
    static let count = 3

    /// From 0 to 1 for once around.
    let turn: Double
    /// The one that is lit. Nil lights them all.
    var lit: Int?

    private static let radius = 21.0
    private static let sweep = 1.2
    private static let colors = [Theme.coral, CanvasTheme.light.apricot.tint.color, CanvasTheme.light.lilac.tint.color]
    private static let dabs: [CasedInk] = (0..<count).map { index in
        let head = Double(index) / Double(count) * 2 * .pi - .pi / 2
        let pen = Pen(weight: 3.8, wobble: 0.3, entry: 1, exit: 0.1, taper: 24, detail: 3)
        return CasedInk([PenStroke(along: Aura.arc(from: head, to: head - sweep, radius: radius), pen: pen, seed: "think\(index)")])
    }

    var body: some View {
        ZStack {
            ForEach(0..<Self.count, id: \.self) { index in
                CasedInkView(ink: Self.dabs[index], color: Self.colors[index])
                    .compositingGroup()
                    .opacity(lit == nil || lit == index ? 1 : 0.4)
            }
        }
        .auraFrame()
        .rotationEffect(.radians(turn * 2 * .pi))
    }
}

// MARK: - Speaking

/// Strokes that spread out from both sides of the ember while it talks. With reduced motion they stand still.
struct SpeakingPulse: View {
    let isMotionReduced: Bool

    private static let period = 1.8

    var body: some View {
        if isMotionReduced {
            SpeakingWaves.still
        } else {
            TimelineView(.animation(minimumInterval: Cycle.frameInterval)) { context in
                SpeakingWaves(progress: Cycle.progress(at: context.date, period: Self.period))
            }
        }
    }
}

struct SpeakingWaves: View {
    /// From 0 to 1 for the way of one wave from the ember outward.
    let progress: Double
    var isStill = false

    static let still = SpeakingWaves(progress: 0.22, isStill: true)

    private static let waves = 2
    private static let radii = 16.5...28.5
    private static let halfSweep = 0.62
    private static let arcs: [PenStroke] = [0.0, .pi].enumerated().map { index, middle in
        let pen = Pen(weight: 2.8, wobble: 0.4, entry: 0.25, exit: 0.25, taper: 10, detail: 3)
        let line = Aura.arc(from: middle - halfSweep, to: middle + halfSweep, radius: radii.lowerBound)
        return PenStroke(along: line, pen: pen, seed: "speak\(index)")
    }

    var body: some View {
        ZStack {
            ForEach(0..<Self.waves, id: \.self) { index in
                wave((progress + Double(index) / Double(Self.waves)).truncatingRemainder(dividingBy: 1))
            }
        }
        .auraFrame()
    }

    private func wave(_ progress: Double) -> some View {
        let fade = min(progress / 0.12, 1) * min((1 - progress) / 0.55, 1)
        return CasedInkView(ink: Self.ink(at: progress))
            .compositingGroup()
            .opacity(isStill ? 1 : fade)
    }

    /// One wave on its way outward, fast at first.
    static func ink(at progress: Double) -> CasedInk {
        let spread = 1 - (1 - progress) * (1 - progress)
        let away = (radii.upperBound - radii.lowerBound) * spread
        return CasedInk(arcs.map { $0.moved { Aura.spread($0) { _ in away } } })
    }
}
