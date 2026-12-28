import SwiftUI
import WispCore

// MARK: - Layout

/// Sizes shared by the drawing here and the window math in Overlay.swift, in points.
enum CompanionMetrics {
    static let emberSize = CGSize(width: 18, height: 24)
    /// Everything the companion draws except the bubble stays this close to its center.
    static let auraRadius = 33.0
    /// From the companion's center to the near edge of the bubble.
    static let bubbleGap = 33.0
    static let bubbleMaxWidth = 240.0
    static let bubbleMaxLines = 4
    /// Half the height of a bubble with the most lines.
    static let bubbleHalfHeight = 44.0
    /// How far a raised or lowered bubble extends past the companion's center.
    static let bubbleOverlap = 16.0
    /// How far sideways the companion needs room for its bubble.
    static let bubbleReach = bubbleGap + bubbleMaxWidth
    /// The companion sits in the middle, with room for a bubble on every side. Even numbers keep the text sharp.
    static let stageSize = CGSize(width: 560, height: 340)
}

/// Where the bubble goes so that it stays on the companion's screen.
struct BubblePlacement: Equatable {
    enum Side { case left, right }
    enum Lift { case raised, level, lowered }

    let side: Side
    let lift: Lift

    /// - Parameters:
    ///   - center: The companion's center, in AppKit global coordinates (y grows upward) like `screen`.
    ///   - side: The side to use. By default it is the right one unless the bubble would leave the screen there.
    init(beside center: CGPoint, in screen: CGRect, side: Side? = nil) {
        self.side = side ?? (center.x + CompanionMetrics.bubbleReach <= screen.maxX ? .right : .left)
        if center.y - CompanionMetrics.bubbleHalfHeight < screen.minY {
            lift = .raised
        } else if center.y + CompanionMetrics.bubbleHalfHeight > screen.maxY {
            lift = .lowered
        } else {
            lift = .level
        }
    }
}

// MARK: - Motion

/// A spot beside a target from which the ember's tip points at it, with its label on the far side.
struct Perch: Equatable {
    let center: CGPoint
    let rotation: Double
    let placement: BubblePlacement
    let label: String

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
}

/// Where the companion is and what carries it on. Every step returns a new value and touches no windows.
struct CompanionMotion: Equatable {
    enum Mode: Equatable {
        /// Keeping up with the pointer.
        case following
        /// On the way to a perch. `elapsed` is in seconds.
        case flying(FlightPath, to: Perch, elapsed: Double)
        case perched(Perch)
        /// On the way back to the pointer, wherever that has moved to.
        case returning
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
}

extension CompanionMotion {
    var isPerched: Bool {
        if case .perched = mode { return true }
        return false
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

    func headingHome() -> CompanionMotion {
        mode == .following ? self : with(mode: .returning)
    }

    func isMoving(home: CGPoint) -> Bool {
        switch mode {
        case .following: return position != home || rotation != Self.restingRotation || opacity < 1
        case .perched(let perch): return rotation != perch.rotation || opacity < 1
        case .flying, .returning: return true
        }
    }

    func advanced(by elapsed: Double, home: CGPoint, isMotionReduced: Bool) -> CompanionMotion {
        guard elapsed > 0 else { return self }
        if isMotionReduced { return faded(by: elapsed, home: home) }
        switch mode {
        case .following: return sprung(to: home, response: Self.followResponse, over: elapsed)
        case .returning: return sprung(to: home, response: Self.returnResponse, over: elapsed)
        case let .flying(path, perch, soFar): return flown(along: path, to: perch, soFar: soFar, over: elapsed)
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
        return CompanionMotion(
            mode: hasLanded ? .perched(perch) : .flying(path, to: perch, elapsed: total),
            position: hasLanded ? perch.center : next,
            velocity: hasLanded
                ? .zero : CGVector(dx: (next.x - position.x) / elapsed, dy: (next.y - position.y) / elapsed),
            // The path counts counterclockwise from the right, the tip clockwise from the top.
            rotation: turned(toward: hasLanded ? perch.rotation : .pi / 2 - path.angle(at: progress), over: elapsed),
            opacity: brightened(over: elapsed)
        )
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
        case .flying(_, let perch, _):
            destination = CompanionMotion(
                mode: .perched(perch), position: perch.center, velocity: .zero, rotation: perch.rotation, opacity: 0
            )
        }
        let dimmed = opacity - elapsed / Self.fadeDuration
        return dimmed > 0 ? with(opacity: dimmed) : destination.with(opacity: 0)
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

    private func with(mode: Mode? = nil, rotation: Double? = nil, opacity: Double? = nil) -> CompanionMotion {
        CompanionMotion(
            mode: mode ?? self.mode, position: position, velocity: velocity,
            rotation: rotation ?? self.rotation, opacity: opacity ?? self.opacity
        )
    }
}

// MARK: - Model

/// What the companion looks like right now. `Overlay` is the only writer; every screen's view reads the same model.
@MainActor
final class CompanionModel: ObservableObject {
    struct Bubble: Equatable {
        /// Each slip of paper is a thing of its own. A new one takes the place of the old one and never grows out of it.
        var id = UUID()
        let text: String
        let placement: BubblePlacement

        /// The same slip on another side of the companion.
        func moved(to placement: BubblePlacement) -> Bubble { Bubble(id: id, text: text, placement: placement) }
    }

    struct Pose: Equatable {
        /// Clockwise turn of the ember's tip from straight up, in radians.
        let rotation: Double
    }

    @Published var phase: AppState.Phase = .idle
    /// Loudness of the dictation, from 0 to 1. Only kept up to date while listening.
    @Published var level = 0.0
    /// Whether the microphone is on yet. Only matters while listening.
    @Published var isMicrophoneReady = false
    @Published var pose = Pose(rotation: 0)
    /// Whether it sits beside a thing and points at it.
    @Published var isPointing = false
    @Published var bubble: Bubble?
    /// What is written beside it, see WrittenVoice.swift.
    @Published var written: WrittenSlip.Look?
    @Published var isMotionReduced = false
    /// Whether the ember is hidden, and only what is written stands there.
    @Published var isAway = false
    /// How much help is still held back, see HintSparks.swift.
    @Published var sparks = HintSparks.Look()
}

// MARK: - Companion

/// The ember with whatever surrounds it in the current phase, centered in a stage of fixed size.
///
/// Nothing here animates while the companion is idle, so an idle Wisp draws no frames.
struct CompanionView: View {
    @ObservedObject var model: CompanionModel

    var body: some View {
        ZStack {
            if !model.isAway {
                aura
                HintSparks(look: model.sparks, pose: model.pose)
                EmberView(pose: model.pose, isDimmed: hasFailed)
            }
        }
        .animation(.easeOut(duration: 0.18), value: model.phase)
        .animation(.easeOut(duration: 0.18), value: model.isPointing)
        .frame(width: CompanionMetrics.stageSize.width, height: CompanionMetrics.stageSize.height)
        .overlay { bubble }
        .overlay { WrittenSlip(look: model.written) }
        .allowsHitTesting(false)
        // VoiceOver gets the same from the spoken answer, the panel and, for failures, an announcement.
        .accessibilityHidden(true)
    }

    private var hasFailed: Bool {
        if case .failed = model.phase { return true }
        return false
    }

    @ViewBuilder private var aura: some View {
        switch model.phase {
        case .idle, .failed:
            EmptyView()
        case .listening:
            ListeningRing(isReady: model.isMicrophoneReady, level: model.level, isMotionReduced: model.isMotionReduced)
                .transition(.opacity)
        case .thinking:
            ThinkingOrbit(isMotionReduced: model.isMotionReduced).transition(.opacity)
        case .speaking:
            // Beside a control the strokes would run over the letters of its name, and its label says enough.
            if !model.isPointing {
                SpeakingPulse(isMotionReduced: model.isMotionReduced)
                    .rotationEffect(.radians(model.pose.rotation))
                    .transition(.opacity)
            }
        }
    }

    private var bubble: some View {
        ZStack {
            if let bubble = model.bubble {
                // It fades in at its own size. Like the labels of the marks, it never grows into place. Without its identity,
                // SwiftUI would stretch a label into the message that follows it.
                LabelBubble(bubble: bubble).id(bubble.id).transition(.opacity)
            }
        }
        .animation(.easeOut(duration: 0.15), value: model.bubble?.id)
    }
}

// MARK: - Bubble

/// A short text on a slip of paper beside the companion: the label of the element it points at, or what went wrong.
private struct LabelBubble: View {
    let bubble: CompanionModel.Bubble

    var body: some View {
        Text(verbatim: bubble.text)
            .font(Theme.labelFont)
            .foregroundStyle(Theme.plum)
            .lineLimit(CompanionMetrics.bubbleMaxLines)
            .padding(.horizontal, PaperSlip.padding.width)
            .padding(.vertical, PaperSlip.padding.height)
            .background { PaperSlip() }
            .frame(width: CompanionMetrics.bubbleMaxWidth, height: regionHeight, alignment: alignment)
            .offset(x: horizontalOffset, y: verticalOffset)
    }

    private var horizontalOffset: Double {
        let distance = CompanionMetrics.bubbleGap + CompanionMetrics.bubbleMaxWidth / 2
        return bubble.placement.side == .right ? distance : -distance
    }

    /// A raised or lowered bubble gets the half of the stage it may use, plus a little past the companion's center.
    private var regionHeight: Double {
        let half = CompanionMetrics.stageSize.height / 2
        return bubble.placement.lift == .level ? half * 2 : half + CompanionMetrics.bubbleOverlap
    }

    private var verticalOffset: Double {
        let distance = (CompanionMetrics.stageSize.height - regionHeight) / 2
        return bubble.placement.lift == .raised ? -distance : distance
    }

    private var alignment: Alignment {
        let horizontal: HorizontalAlignment = bubble.placement.side == .right ? .leading : .trailing
        switch bubble.placement.lift {
        case .raised: return Alignment(horizontal: horizontal, vertical: .bottom)
        case .level: return Alignment(horizontal: horizontal, vertical: .center)
        case .lowered: return Alignment(horizontal: horizontal, vertical: .top)
        }
    }
}
