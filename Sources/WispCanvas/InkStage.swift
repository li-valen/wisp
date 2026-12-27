import SwiftUI

/// Something that can be turned into ink.
protocol InkSource: Equatable {
    func elements(_ theme: CanvasTheme) -> [InkElement]
}

/// Draws a source and brings its changes to life. The clock runs only while something moves.
struct InkStage<Source: InkSource>: View {
    private struct Scene: Equatable {
        let source: Source
        let theme: CanvasTheme
    }

    let source: Source
    let theme: CanvasTheme
    /// A fixed moment of every arrival, for a still picture. Nil for a live drawing.
    let progress: Double?

    @Environment(\.accessibilityReduceMotion) private var isMotionReduced
    @State private var motion = InkMotion()

    var body: some View {
        if let progress { still(at: progress) } else { live }
    }

    private func still(at progress: Double) -> some View {
        let elements = source.elements(theme)
        return Canvas { context, _ in
            context.withCGContext { cg in
                elements.forEach { $0.draw(in: cg, .init(progress: progress, isFade: isMotionReduced)) }
            }
        }
    }

    private var live: some View {
        TimelineView(.animation(paused: motion.isSettled)) { timeline in
            Canvas { [motion, isMotionReduced] context, _ in
                context.withCGContext { motion.draw(in: $0, at: timeline.date, isFade: isMotionReduced) }
            }
        }
        .onChange(of: Scene(source: source, theme: theme), initial: true) { _, scene in
            motion = motion.receiving(scene.source.elements(scene.theme), at: .now)
        }
        .task(id: motion.version) {
            // A canceled wait means that a newer change has its own.
            guard (try? await Task.sleep(for: .seconds(InkMotion.longest + 0.05))) != nil else { return }
            motion = motion.settled()
        }
    }
}
