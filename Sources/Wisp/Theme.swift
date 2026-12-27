import SwiftUI

/// Wisp's colors and fonts. The palette is fixed on purpose: the companion floats over other apps, so it cannot rely on
/// the system appearance to stand out.
enum Theme {
    /// The ember itself, and the main accent.
    static let coral = Color(red: 0xFF / 255, green: 0x6B / 255, blue: 0x4A / 255)
    /// The ember's core, and surfaces that carry plum text.
    static let cream = Color(red: 0xFF / 255, green: 0xF4 / 255, blue: 0xE8 / 255)
    /// Text on cream, dark surfaces and shadows.
    static let plum = Color(red: 0x2A / 255, green: 0x1A / 255, blue: 0x2E / 255)
    /// "Ready": a granted permission, a saved key.
    static let sage = Color(red: 0x8F / 255, green: 0xBF / 255, blue: 0x9F / 255)

    static let titleFont = Font.system(size: 15, weight: .semibold, design: .rounded)
    static let bodyFont = Font.system(size: 13, design: .rounded)
    static let captionFont = Font.system(size: 11, design: .rounded)
    /// The companion's label bubble.
    static let labelFont = Font.system(size: 13, weight: .medium, design: .rounded)
}

// MARK: - Ember

/// A rounded teardrop with a softly bent flank, like an ember caught in a draft.
///
/// The tip is at the top center of the rectangle, so rotating the shape around its center aims the tip.
struct EmberShape: Shape {
    func path(in rect: CGRect) -> Path {
        func at(_ x: Double, _ y: Double) -> CGPoint {
            CGPoint(x: rect.minX + x * rect.width, y: rect.minY + y * rect.height)
        }

        var path = Path()
        path.move(to: at(0.42, 0.07))
        path.addQuadCurve(to: at(0.59, 0.06), control: at(0.50, -0.04))
        path.addCurve(to: at(1.00, 0.63), control1: at(0.70, 0.24), control2: at(1.00, 0.40))
        path.addCurve(to: at(0.50, 1.00), control1: at(1.00, 0.84), control2: at(0.78, 1.00))
        path.addCurve(to: at(0.00, 0.63), control1: at(0.22, 1.00), control2: at(0.00, 0.84))
        path.addCurve(to: at(0.42, 0.07), control1: at(0.00, 0.38), control2: at(0.40, 0.34))
        path.closeSubpath()
        return path
    }
}

/// The teardrop and its lighter core. The cream rim keeps it visible on red and orange backgrounds.
struct EmberView: View {
    let pose: CompanionModel.Pose
    let isPulsing: Bool
    let isDimmed: Bool

    private static let pulsePeriod = 0.9
    private static let pulseDepth = 0.08

    var body: some View {
        TimelineView(.animation(minimumInterval: Cycle.frameInterval, paused: !isPulsing)) { context in
            ember.scaleEffect(isPulsing ? pulseScale(at: context.date) : 1)
        }
    }

    private var ember: some View {
        ZStack {
            // The shadow belongs to the bottom shape alone, or every layer would darken the ones below it.
            EmberShape().fill(Theme.coral).shadow(color: Theme.plum.opacity(0.45), radius: 3)
            EmberShape()
                .fill(Theme.cream.opacity(0.9))
                .frame(width: CompanionMetrics.emberSize.width * 0.42, height: CompanionMetrics.emberSize.height * 0.42)
                .offset(y: CompanionMetrics.emberSize.height * 0.17)
            EmberShape().stroke(Theme.cream, lineWidth: 1.25)
        }
        .frame(width: CompanionMetrics.emberSize.width, height: CompanionMetrics.emberSize.height)
        .saturation(isDimmed ? 0.25 : 1)
        .scaleEffect(x: 1 - pose.stretch / 2, y: 1 + pose.stretch)
        .rotationEffect(.radians(pose.rotation))
    }

    private func pulseScale(at date: Date) -> Double {
        1 + Self.pulseDepth * sin(Cycle.progress(at: date, period: Self.pulsePeriod) * 2 * .pi)
    }
}

// MARK: - Around the ember

/// Turns the clock into a repeating 0..<1 progress.
private enum Cycle {
    static let frameInterval = 1.0 / 60

    static func progress(at date: Date, period: Double) -> Double {
        date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: period) / period
    }
}

/// A ring that grows and brightens with the voice. It redraws only when the level changes. Until the microphone is on it is
/// a thin dotted circle, so nobody starts talking too early.
struct ListeningRing: View {
    let isReady: Bool
    let level: Double
    let isMotionReduced: Bool

    private static let restingDiameter = 36.0
    private static let growth = 18.0

    var body: some View {
        if isReady { ring } else { waitingRing }
    }

    private var waitingRing: some View {
        let dots = StrokeStyle(lineWidth: 2.5, lineCap: .round, dash: [0.1, 7])
        return Circle()
            .stroke(Theme.plum.opacity(0.35), style: StrokeStyle(lineWidth: 4, lineCap: .round, dash: dots.dash))
            .overlay(Circle().stroke(Theme.cream, style: dots))
            .frame(width: Self.restingDiameter, height: Self.restingDiameter)
    }

    private var ring: some View {
        let loudness = level.isFinite ? min(max(level, 0), 1) : 0
        let diameter = Self.restingDiameter + (isMotionReduced ? 0 : loudness * Self.growth)
        return Circle()
            .fill(Theme.coral.opacity(0.10 + loudness * 0.18))
            .overlay(Circle().strokeBorder(Theme.cream.opacity(0.8), lineWidth: 3.5))
            .overlay(Circle().inset(by: 0.75).strokeBorder(Theme.coral.opacity(0.55 + loudness * 0.45), lineWidth: 2))
            .frame(width: diameter, height: diameter)
            .animation(.easeOut(duration: 0.1), value: loudness)
    }
}

/// Three sparks chasing each other around the ember. With reduced motion they stay put and light up in turn.
struct ThinkingOrbit: View {
    let isMotionReduced: Bool

    private static let sparks = 3
    private static let radius = 21.0
    private static let period = 1.3
    private static let spacing = 0.085
    private static let stepInterval = 0.5

    var body: some View {
        if isMotionReduced {
            TimelineView(.periodic(from: .now, by: Self.stepInterval)) { context in
                let step = Int(context.date.timeIntervalSinceReferenceDate / Self.stepInterval) % Self.sparks
                ZStack {
                    ForEach(0..<Self.sparks, id: \.self) { index in
                        spark(size: 5, turn: Double(index) / Double(Self.sparks) - 0.25)
                            .opacity(index == step ? 1 : 0.35)
                    }
                }
                .animation(.easeInOut(duration: 0.3), value: step)
            }
        } else {
            TimelineView(.animation(minimumInterval: Cycle.frameInterval)) { context in
                let progress = Cycle.progress(at: context.date, period: Self.period)
                ZStack {
                    ForEach(0..<Self.sparks, id: \.self) { index in
                        spark(size: 6 - Double(index) * 1.25, turn: progress - Double(index) * Self.spacing)
                            .opacity(1 - Double(index) * 0.28)
                    }
                }
            }
        }
    }

    private func spark(size: Double, turn: Double) -> some View {
        Circle()
            .fill(Theme.coral)
            .overlay(Circle().stroke(Theme.cream, lineWidth: 1))
            .frame(width: size, height: size)
            .offset(x: cos(turn * 2 * .pi) * Self.radius, y: sin(turn * 2 * .pi) * Self.radius)
    }
}

/// Rings that spread out from the ember while it talks. With reduced motion it is one still ring.
struct SpeakingPulse: View {
    let isMotionReduced: Bool

    private static let rings = 2
    private static let period = 1.8
    private static let radii = 12.0...28.0

    var body: some View {
        if isMotionReduced {
            ring(radius: 20, opacity: 0.7)
        } else {
            TimelineView(.animation(minimumInterval: Cycle.frameInterval)) { context in
                let progress = Cycle.progress(at: context.date, period: Self.period)
                ZStack {
                    ForEach(0..<Self.rings, id: \.self) { index in
                        let delay = Double(index) / Double(Self.rings)
                        spreadingRing((progress + delay).truncatingRemainder(dividingBy: 1))
                    }
                }
            }
        }
    }

    private func spreadingRing(_ progress: Double) -> some View {
        let spread = 1 - (1 - progress) * (1 - progress)
        let radius = Self.radii.lowerBound + (Self.radii.upperBound - Self.radii.lowerBound) * spread
        return ring(radius: radius, opacity: (1 - progress) * 0.85)
    }

    private func ring(radius: Double, opacity: Double) -> some View {
        Circle()
            .stroke(Theme.coral, lineWidth: 2)
            .overlay(Circle().inset(by: -1.5).stroke(Theme.cream.opacity(0.6), lineWidth: 1))
            .frame(width: radius * 2, height: radius * 2)
            .opacity(opacity)
    }
}
