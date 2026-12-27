import SwiftUI
import WispCanvas

// MARK: - Ink over other apps

/// Strokes with a plum edge and a cream rim, like the marks Wisp draws on the screen. One of the three stands out on any
/// background, light, dark or busy.
struct CasedInk: Sendable {
    static let weight: CGFloat = 2.4
    /// How much wider the layers under a stroke are.
    static let edgeCasing: CGFloat = 1.8
    static let rimCasing: CGFloat = 4

    let rim: Path
    let edge: Path
    let core: Path

    init(_ strokes: [PenStroke]) {
        func layer(_ extra: CGFloat) -> Path {
            strokes.reduce(into: Path()) { $0.addPath(Path($1.widened(by: extra).path)) }
        }
        (rim, edge, core) = (layer(Self.rimCasing), layer(Self.edgeCasing), layer(0))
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
    static func spread(_ point: CGPoint, by distance: Double) -> CGPoint {
        let (x, y) = (point.x - side / 2, point.y - side / 2)
        return Self.point(angle: atan2(y, x), radius: hypot(x, y) + distance)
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

/// The teardrop with its lighter core. It turns to point, but it never stretches or swells and trails nothing: the owner wants
/// one shape that stays as it is.
struct EmberView: View {
    let pose: CompanionModel.Pose
    let isDimmed: Bool

    private static let drawing = EmberDrawing(size: CompanionMetrics.emberSize, weight: 1.7, rimWidth: 1.5)

    var body: some View {
        EmberArt(drawing: Self.drawing, flame: isDimmed ? Theme.ash : Theme.coral).rotationEffect(.radians(pose.rotation))
    }
}

// MARK: - Listening

/// A ring that grows with the voice and stays round. It redraws only when the level changes. Until the microphone is on it is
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
            Circle().fill(Theme.coral.opacity(0.1)).padding(Aura.side / 2 - VoiceRing.radius(at: reach))
            VoiceRing(loudness: reach, swell: swell, layer: .rim).fill(Theme.cream)
            VoiceRing(loudness: reach, swell: swell, layer: .edge).fill(Theme.plum)
            VoiceRing(loudness: reach, swell: swell, layer: .core).fill(Theme.coral)
        }
        .auraFrame()
        .animation(.easeOut(duration: 0.1), value: loudness)
    }
}

/// One layer of the ring. The pen went around once; the voice only pushes that line outward.
struct VoiceRing: Shape {
    enum Layer: CaseIterable { case rim, edge, core }

    /// How much thicker a loud voice makes the line, and how much when the ring may not grow.
    static let swell = 0.9
    static let stillSwell = 2.6

    static let restingRadius = 19.0
    private static let growth = 6.6

    static func radius(at loudness: Double) -> Double { restingRadius + loudness * growth }

    var loudness: Double
    /// How much thicker the line is than at rest.
    var swell = 0.0
    let layer: Layer

    var animatableData: AnimatablePair<Double, Double> {
        get { AnimatablePair(loudness, swell) }
        set { (loudness, swell) = (newValue.first, newValue.second) }
    }

    private static let layers: [Layer: PenStroke] = {
        let inset = Aura.side / 2 - restingRadius
        let circle = CGPath(ellipseIn: CGRect(x: 0, y: 0, width: Aura.side, height: Aura.side).insetBy(dx: inset, dy: inset), transform: nil)
        let pen = Pen(weight: CasedInk.weight, wobble: 0.6, entry: 0.2, exit: 0.2, taper: 14, overshoot: 14, drift: 1.4, detail: 3)
        let line = PenStroke(around: circle, pen: pen, seed: "listening")
        return [.rim: line.widened(by: CasedInk.rimCasing), .edge: line.widened(by: CasedInk.edgeCasing), .core: line]
    }()

    func path(in rect: CGRect) -> Path {
        guard let line = Self.layers[layer] else { return Path() }
        let reach = Self.radius(at: loudness) - Self.restingRadius
        return Path(line.widened(by: swell).moved { Aura.spread($0, by: reach) }.path)
    }
}

private struct WaitingRing: View {
    private static let dabs = 12
    private static let ink = CasedInk((0..<dabs).map { index in
        let angle = Double(index) / Double(dabs) * 2 * .pi
        let pen = Pen(weight: 0.9, wobble: 0.2, entry: 0.8, exit: 0.6, taper: 2, detail: 4)
        return PenStroke(along: Aura.arc(from: angle, to: angle + 0.16, radius: VoiceRing.restingRadius), pen: pen, seed: "wait\(index)")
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
    private static let colors = [Theme.coral, Theme.apricot, Theme.ink.lilac.tint.color]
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
        return CasedInk(arcs.map { $0.moved { Aura.spread($0, by: away) } })
    }
}
