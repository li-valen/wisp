import Combine
import SwiftUI

/// Sparks that are not lit yet, trailing behind the ember: one for each rung of help that can still be asked for.
struct HintSparks: View {
    struct Look: Equatable {
        var count = 0
        /// They have been there for a while, so they are gone from the screen. The help is not.
        var isFaded = false
    }

    let look: Look
    let pose: CompanionModel.Pose
    let isMotionReduced: Bool

    private static let radius = 21.0
    private static let size = 6.0
    /// Between two sparks, in radians.
    private static let spacing = 0.56

    var body: some View {
        ZStack {
            ForEach(0..<look.count, id: \.self) { index in
                spark.offset(place(of: index)).transition(transition(at: index))
            }
        }
        .opacity(look.isFaded ? 0 : 1)
        .animation(.easeOut(duration: isMotionReduced ? 0.15 : 0.35), value: look)
    }

    /// Cold: the plum of ash in the cream rim that everything of Wisp's has, so it shows on any background.
    private var spark: some View {
        Circle()
            .fill(Theme.plum.opacity(0.62))
            .overlay(Circle().stroke(Theme.cream, lineWidth: 1.4))
            .frame(width: Self.size, height: Self.size)
            .shadow(color: Theme.plum.opacity(0.35), radius: 1.5)
    }

    /// Opposite the tip, so they never cover what the ember points at. The row stays centered on the tail.
    private func place(of index: Int) -> CGSize {
        let turn = pose.rotation + .pi + (Double(look.count - 1) / 2 - Double(index)) * Self.spacing
        return CGSize(width: sin(turn) * Self.radius, height: -cos(turn) * Self.radius)
    }

    /// The one that is asked for flies into the ember.
    private func transition(at index: Int) -> AnyTransition {
        guard !isMotionReduced else { return .opacity }
        let place = place(of: index)
        return .asymmetric(
            insertion: .scale(scale: 0.3).combined(with: .opacity),
            removal: .offset(x: -place.width, y: -place.height).combined(with: .opacity)
        )
    }
}

extension HintSparks {
    /// How long they stay once Wisp is quiet.
    static let stay: DispatchQueue.SchedulerTimeType.Stride = .seconds(20)

    /// What to show, from what is held back and from what Wisp is doing. While Wisp listens or thinks, its ring needs the place.
    @MainActor
    static func looks(of state: AppState, stay: DispatchQueue.SchedulerTimeType.Stride = stay) -> AnyPublisher<Look, Never> {
        let count = state.tutor.$ladder.map { $0?.left ?? 0 }.removeDuplicates()
        return count.combineLatest(state.$phase.removeDuplicates()).map { count, phase -> AnyPublisher<Look, Never> in
            let shown = Just(Look(count: count))
            switch phase {
            case .listening, .thinking: return Just(Look(count: count, isFaded: true)).eraseToAnyPublisher()
            case .idle, .failed where count > 0:
                let faded = Just(Look(count: count, isFaded: true)).delay(for: stay, scheduler: DispatchQueue.main)
                return shown.append(faded).eraseToAnyPublisher()
            case .idle, .failed, .speaking: return shown.eraseToAnyPublisher()
            }
        }
        .switchToLatest().removeDuplicates().eraseToAnyPublisher()
    }
}
