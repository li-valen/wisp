import SwiftUI

/// A plane on its sheet of paper. It moves once when its matrix arrives, and again when it is asked to.
struct PlaneView: View {
    let plane: LaidOutPlane
    /// A fixed moment of the motion, for a still picture. Nil for a live one.
    let progress: Double?
    let showsPaper: Bool

    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var isMotionReduced

    var body: some View {
        let paper = MathSheet.paper(title: plane.title, size: plane.size, room: plane.room)
        ZStack(alignment: .topLeading) {
            BoardView(laidOut: paper, progress: progress.map { _ in 1 }, showsPaper: showsPaper)
            PlaneStage(plane: plane, theme: .resolved(for: colorScheme), progress: progress, isMotionReduced: isMotionReduced)
                .frame(width: plane.size.width, height: plane.size.height)
                .allowsHitTesting(false)
        }
        .frame(width: plane.size.width, height: plane.size.height, alignment: .topLeading)
    }
}

/// Draws a plane and moves it. The clock runs only while something moves, and what is still is a picture.
struct PlaneStage: View {
    private struct Scene: Equatable {
        let plane: LaidOutPlane
        let theme: CanvasTheme
    }

    private struct Rest: Equatable {
        let version: Int
        let displayScale: CGFloat
    }

    let plane: LaidOutPlane
    let theme: CanvasTheme
    let progress: Double?
    let isMotionReduced: Bool
    /// Called for every frame that is drawn while something moves.
    var onFrame: () -> Void = {}

    @Environment(\.displayScale) private var displayScale
    @State private var show: PlaneShow?
    /// The drawing at rest. Nil while something moves.
    @State private var picture: InkPicture?
    /// Stops the clock, also in the odd case that there is no picture to take over.
    @State private var isResting = false

    var body: some View {
        ZStack(alignment: .topLeading) {
            Color.clear
            if let progress {
                PlanePicture(picture: PlaneInk(plane, theme).picture(at: progress, displayScale: displayScale))
            } else if let picture {
                PlanePicture(picture: picture)
            } else if let show {
                moving(show)
            }
        }
        .onChange(of: Scene(plane: plane, theme: theme), initial: true) { _, scene in
            guard progress == nil else { return }
            show = PlaneShow(scene.plane, scene.theme, after: show, resting: picture, displayScale: displayScale, isStill: isMotionReduced, at: .now)
            (picture, isResting) = (nil, false)
        }
        .task(id: show.map { Rest(version: $0.version, displayScale: displayScale) }) { await rest() }
    }

    /// One canvas for everything, so that what fades and what moves are always of the same moment.
    private func moving(_ show: PlaneShow) -> some View {
        TimelineView(.animation(paused: isResting)) { timeline in
            Canvas { context, _ in
                onFrame()
                let arrival = show.arrival(at: timeline.date)
                Self.draw(show.old, in: context, opacity: arrival.old)
                context.opacity = arrival.new
                context.drawLayer { layer in
                    Self.draw(show.background, in: layer, opacity: 1)
                    layer.withCGContext { show.ink.draw(in: $0, at: show.moment(at: timeline.date)) }
                }
            }
        }
    }

    private static func draw(_ picture: InkPicture?, in context: GraphicsContext, opacity: Double) {
        guard let picture, opacity > 0 else { return }
        var context = context
        context.opacity *= opacity
        context.draw(Image(decorative: picture.image, scale: 1), in: picture.frame)
    }

    /// Puts a picture in the place of the moving drawing, once that is done.
    private func rest() async {
        guard progress == nil, let show else { return }
        // A canceled wait means that a newer change has its own.
        guard (try? await Task.sleep(for: .seconds(show.end.timeIntervalSinceNow + PlaneShow.pause))) != nil else { return }
        let displayScale = displayScale
        let resting = await Task.detached(priority: .userInitiated) { show.ink.picture(at: 1, displayScale: displayScale) }.value
        guard !Task.isCancelled else { return }
        (picture, isResting) = (resting, true)
    }
}

private struct PlanePicture: View {
    let picture: InkPicture?

    var body: some View {
        if let picture {
            Image(decorative: picture.image, scale: CGFloat(picture.image.width) / picture.frame.width)
                .offset(x: picture.frame.minX, y: picture.frame.minY)
        }
    }
}
