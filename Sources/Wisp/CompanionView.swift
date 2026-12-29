import SwiftUI
import WispCanvas
import WispCore

// MARK: - Layout

/// Sizes shared by the drawing here and the window math in Overlay.swift, in points.
enum CompanionMetrics {
    static let emberSize = CGSize(width: 18, height: 24)
    /// Everything the companion draws except the bubble stays this close to its center.
    static let auraRadius = 33.0
    /// From the companion's center to the near edge of the bubble.
    static let bubbleGap = 33.0
    /// The same for the name of what it points at. Nothing goes around the companion then.
    static let labelGap = 18.0
    /// How far that moves away from the words beside the place it points at.
    static let labelClearance = 5.0
    static let bubbleMaxWidth = 240.0
    static let bubbleMaxLines = 4
    /// Half the height of a bubble with the most lines.
    static let bubbleHalfHeight = 44.0
    /// How far a raised or lowered bubble extends past the companion's center.
    static let bubbleOverlap = 16.0
    /// How far sideways the companion needs room for its bubble.
    static let bubbleReach = bubbleGap + bubbleMaxWidth
    /// How far sideways it needs room for its largest slip.
    static let slipReach = 280.0
    /// The companion sits in the middle, with room for a bubble on every side, and for a slip beyond the label of a mark. Even numbers keep the
    /// text sharp.
    static let stageSize = CGSize(width: 760, height: 340)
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

// MARK: - Model

/// What the companion looks like right now. `Overlay` is the only writer; every screen's view reads the same model.
@MainActor
final class CompanionModel: ObservableObject {
    struct Bubble: Equatable {
        /// Each slip of paper is a thing of its own. A new one takes the place of the old one and never grows out of it.
        var id = UUID()
        let text: String
        let placement: BubblePlacement
        /// For the name of what it points at. Nil for a message.
        var tint: MarkTint?

        /// The same slip on another side of the companion.
        func moved(to placement: BubblePlacement) -> Bubble { Bubble(id: id, text: text, placement: placement, tint: tint) }
    }

    /// The place that it points at.
    struct Spot: Equatable {
        /// From the middle of the companion, with y down.
        let offset: CGSize
        let tint: MarkTint
    }

    struct Pose: Equatable {
        /// Clockwise turn of the ember's tip from straight up, in radians.
        let rotation: Double
    }

    @Published var phase: AppState.Phase = .idle
    /// Whether a question of Wisp's is open. Nothing goes on then, and nothing moves around the ember.
    @Published var isAsking = false
    /// Loudness of the dictation, from 0 to 1. Only kept up to date while listening.
    @Published var level = 0.0
    /// Whether the microphone is on yet. Only matters while listening.
    @Published var isMicrophoneReady = false
    /// Whether Wisp listens without a key, see HandsFree.swift. The ring is there for exactly as long, whatever else goes on.
    @Published var isEarOpen = false
    @Published var pose = Pose(rotation: 0)
    /// Whether it sits beside a thing and points at it, draws, or is on its way to that.
    @Published var isPointing = false
    @Published var spot: Spot?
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
                if let spot = model.spot { SpotRing(tint: spot.tint, isMotionReduced: model.isMotionReduced).offset(spot.offset).transition(.opacity) }
                aura
                HintSparks(look: model.sparks, pose: model.pose)
                EmberView(pose: model.pose, isDimmed: hasFailed)
            }
        }
        .animation(.easeOut(duration: 0.18), value: model.phase)
        .animation(.easeOut(duration: 0.18), value: model.isEarOpen)
        .animation(.easeOut(duration: 0.18), value: model.isAsking)
        .animation(.easeOut(duration: 0.18), value: model.isPointing)
        .animation(.easeOut(duration: 0.18), value: model.spot)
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
        case _ where model.isEarOpen, .listening:
            ListeningRing(isReady: model.isMicrophoneReady, level: model.level, isMotionReduced: model.isMotionReduced)
                .transition(.opacity)
        case .idle, .failed:
            EmptyView()
        case .thinking:
            // As below, and it may be drawing while Claude still writes for somebody else.
            if !model.isPointing, !model.isAsking { ThinkingOrbit(isMotionReduced: model.isMotionReduced).transition(.opacity) }
        case .speaking:
            // Beside a control the strokes would run over the letters of its name, and its label says enough.
            if !model.isPointing {
                SpeakingPulse(isMotionReduced: model.isMotionReduced)
                    .rotationEffect(.radians(model.pose.rotation))
                    .transition(.opacity)
            }
        }
    }

    /// The name of a thing comes up softly from a little below, as the labels of marks do.
    private func appearing(_ bubble: CompanionModel.Bubble) -> AnyTransition {
        bubble.tint == nil || model.isMotionReduced ? .opacity : .asymmetric(insertion: .opacity.combined(with: .offset(y: 7)), removal: .opacity)
    }

    private var bubble: some View {
        ZStack {
            if let bubble = model.bubble {
                // It fades in at its own size. Like the labels of the marks, it never grows into place. Without its identity,
                // SwiftUI would stretch a label into the message that follows it.
                LabelBubble(bubble: bubble, isAbove: (model.spot?.offset.height ?? 0) > 0).id(bubble.id).transition(appearing(bubble))
            }
        }
        .animation(.easeOut(duration: 0.15), value: model.bubble?.id)
    }
}

// MARK: - Bubble

/// A short text on a slip of paper beside the companion: the label of the element it points at, or what went wrong.
private struct LabelBubble: View {
    let bubble: CompanionModel.Bubble
    /// Whether the companion stands above the thing it points at.
    let isAbove: Bool

    var body: some View {
        slip
            .frame(width: CompanionMetrics.bubbleMaxWidth, height: regionHeight, alignment: alignment)
            .offset(x: horizontalOffset, y: verticalOffset)
    }

    @ViewBuilder private var slip: some View {
        let text = Text(verbatim: bubble.text).lineLimit(CompanionMetrics.bubbleMaxLines)
        if let tint = bubble.tint {
            text.markLabel(tint)
        } else {
            text.font(Theme.labelFont)
                .foregroundStyle(Theme.plum)
                .padding(.horizontal, PaperSlip.padding.width)
                .padding(.vertical, PaperSlip.padding.height)
                .background { PaperSlip() }
        }
    }

    private var horizontalOffset: Double {
        let gap = bubble.tint == nil ? CompanionMetrics.bubbleGap : CompanionMetrics.labelGap
        let distance = gap + CompanionMetrics.bubbleMaxWidth / 2
        return bubble.placement.side == .right ? distance : -distance
    }

    /// A raised or lowered bubble gets the half of the stage it may use, plus a little past the companion's center.
    private var regionHeight: Double {
        let half = CompanionMetrics.stageSize.height / 2
        return bubble.placement.lift == .level ? half * 2 : half + CompanionMetrics.bubbleOverlap
    }

    private var verticalOffset: Double {
        let distance = (CompanionMetrics.stageSize.height - regionHeight) / 2
        let clearance = bubble.tint == nil ? 0 : isAbove ? -CompanionMetrics.labelClearance : CompanionMetrics.labelClearance
        return (bubble.placement.lift == .raised ? -distance : distance) + clearance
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
