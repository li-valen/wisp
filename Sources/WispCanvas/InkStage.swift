import SwiftUI

/// Something that can be turned into ink.
protocol InkSource: Equatable {
    func elements(_ theme: CanvasTheme) -> [InkElement]
}

/// Draws a source and brings its changes to life. The clock runs only while something moves, and what is still is a picture.
struct InkStage<Source: InkSource>: View {
    private struct Scene: Equatable {
        let source: Source
        let theme: CanvasTheme
    }

    private struct Rest: Equatable {
        let version: Int
        let displayScale: CGFloat
    }

    let source: Source
    let theme: CanvasTheme
    let size: CGSize
    /// A fixed moment of every arrival, for a still picture. Nil for a live drawing.
    let progress: Double?

    @Environment(\.accessibilityReduceMotion) private var isMotionReduced
    @Environment(\.displayScale) private var displayScale
    @State private var motion = InkMotion()
    /// The drawing at rest. Nil while something moves.
    @State private var picture: InkPicture?

    var body: some View {
        if let progress { still(at: progress) } else { live }
    }

    private func still(at progress: Double) -> some View {
        ZStack(alignment: .topLeading) {
            Color.clear
            if let picture = InkPicture(
                of: source.elements(theme), in: size, displayScale: displayScale, stage: .init(progress: progress, isFade: isMotionReduced)
            ) { PictureView(picture: picture) }
        }
    }

    private var live: some View {
        ZStack(alignment: .topLeading) {
            Color.clear
            if let picture { PictureView(picture: picture) } else { moving }
        }
        .onChange(of: Scene(source: source, theme: theme), initial: true) { _, scene in
            picture = nil
            motion = motion.receiving(scene.source.elements(scene.theme), at: .now)
        }
        .task(id: Rest(version: motion.version, displayScale: displayScale)) {
            // A canceled wait means that a newer change has its own.
            let rest = motion.isSettled ? 0 : max(0, motion.restsAt.timeIntervalSinceNow) + 0.05
            guard (try? await Task.sleep(for: .seconds(rest))) != nil else { return }
            let (elements, size, displayScale) = (motion.elements, size, displayScale)
            let resting = await Task.detached(priority: .userInitiated) {
                InkPicture(of: elements, in: size, displayScale: displayScale)
            }.value
            guard !Task.isCancelled else { return }
            motion = motion.settled()
            picture = resting
        }
    }

    private var moving: some View {
        TimelineView(.animation(paused: motion.isSettled)) { timeline in
            Canvas { [motion, isMotionReduced] context, _ in
                context.withCGContext { motion.draw(in: $0, at: timeline.date, isFade: isMotionReduced) }
            }
        }
    }
}

private struct PictureView: View {
    let picture: InkPicture

    var body: some View {
        Image(decorative: picture.image, scale: CGFloat(picture.image.width) / picture.frame.width)
            .offset(x: picture.frame.minX, y: picture.frame.minY)
    }
}
