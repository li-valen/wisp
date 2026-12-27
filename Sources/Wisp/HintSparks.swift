import Combine
import SwiftUI

/// Sparks beside the ember that are not lit yet: one for each rung of help that can still be asked for.
///
/// Like everything else around the ember they only fade in and out. None of them moves or grows when another one goes.
struct HintSparks: View {
    struct Look: Equatable {
        var count = 0
        /// They have been there for a while, so they are gone from the screen. The help is not.
        var isFaded = false
    }

    let look: Look
    let pose: CompanionModel.Pose

    /// An ember as small as the pen can draw it, in the color of one that has gone out.
    private static let drawing = EmberDrawing(size: CGSize(width: 6.5, height: 8.5), weight: 1.2, rimWidth: 1.2)
    private static let radius = 23.0
    /// From the middle, in radians. The first one stays the longest, so it has the middle.
    private static let places = [0, -0.54, 0.54]

    var body: some View {
        ZStack {
            ForEach(Array(Self.places.enumerated().prefix(look.count)), id: \.offset) { _, place in
                spark(at: place).transition(.opacity)
            }
        }
        .opacity(look.isFaded ? 0 : 1)
        .animation(.easeOut(duration: 0.25), value: look)
    }

    /// Opposite the tip, so they never cover what the ember points at.
    private func spark(at place: Double) -> some View {
        let turn = pose.rotation + .pi + place
        return EmberArt(drawing: Self.drawing, flame: Theme.ash)
            .offset(x: sin(turn) * Self.radius, y: -cos(turn) * Self.radius)
    }
}

extension HintSparks {
    /// How long they stay once Wisp is quiet.
    nonisolated static let stay: DispatchQueue.SchedulerTimeType.Stride = .seconds(20)

    /// What to show, from what is held back and from what Wisp is doing. While Wisp listens or thinks, its ring needs the place.
    @MainActor
    static func looks(of state: AppState, stay: DispatchQueue.SchedulerTimeType.Stride = stay) -> AnyPublisher<Look, Never> {
        let count = state.tutor.$ladder.map { $0?.left ?? 0 }.removeDuplicates()
        return count.combineLatest(state.$phase.removeDuplicates()).map { count, phase -> AnyPublisher<Look, Never> in
            let (shown, faded) = (Just(Look(count: count)), Just(Look(count: count, isFaded: true)))
            switch phase {
            case .listening, .thinking: return faded.eraseToAnyPublisher()
            case .speaking: return shown.eraseToAnyPublisher()
            case .idle, .failed: return shown.append(faded.delay(for: stay, scheduler: DispatchQueue.main)).eraseToAnyPublisher()
            }
        }
        .switchToLatest().removeDuplicates().eraseToAnyPublisher()
    }
}
