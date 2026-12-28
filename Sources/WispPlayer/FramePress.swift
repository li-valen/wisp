import CoreGraphics
import Foundation
import WispCanvas
import WispVisuals

/// Everything that is needed for one frame of a play.
struct Frame: Sendable {
    let picture: any MovingPicture
    /// The time of the reel.
    let time: Double
    let captionTime: Double
    let strip: StageStrip
    /// What the voice points at.
    var lit: String?
    /// How much of what was on the paper before has gone, from 0 to 1. Nil when nothing makes way for anything.
    var arrival: Double?

    /// Only what changes. The paper and all that keeps still lie under it.
    func draw(in context: CGContext) {
        let scene = picture as? StageScene
        if let lit, let scene { scene.highlight(lit, at: time).forEach { $0.draw(in: context) } }
        picture.draw(in: context, at: time)
        picture.caption(at: captionTime).forEach { $0.draw(in: context) }
        strip.marks(scene?.brush.theme ?? .light).forEach { $0.draw(in: context) }
    }
}

/// A frame that is ready to be shown.
struct Print: Sendable {
    let ink: InkBuffer
    let traceStrength: Double
}

/// The layers that stay the same during a play: the paper with all that lies under the first thing that moves, and where things are going.
struct Plates: Sendable {
    let paper: InkBuffer
    let traces: InkBuffer?
}

/// Prints frames into a few buffers that take turns. All of it happens on one queue, away from the main thread.
final class FramePress: @unchecked Sendable {
    private let queue = DispatchQueue(label: "com.valen.wisp.player", qos: .userInteractive)
    /// One is shown, one is on its way, one is drawn, and one more is kept while it fades.
    private static let mostBuffers = 5

    // Only used on the queue.
    private var buffers: [InkBuffer] = []
    private var last: Print?
    /// What makes way for the frames that come now.
    private var leaving: (picture: CGImage, traceStrength: Double)?

    // MARK: - What the player asks for. Answers come on the main thread.

    func prepare(_ picture: any MovingPicture, scale: CGFloat, _ done: @escaping @MainActor @Sendable (Plates?) -> Void) {
        queue.async {
            let plates = Self.plates(picture, scale: scale)
            DispatchQueue.main.async { MainActor.assumeIsolated { done(plates) } }
        }
    }

    /// Nil when there is no free buffer. The next frame is due soon anyway.
    func print(_ frame: Frame, scale: CGFloat, _ done: @escaping @MainActor @Sendable (Print?) -> Void) {
        queue.async { [self] in
            let print = make(frame, scale: scale)
            DispatchQueue.main.async { MainActor.assumeIsolated { done(print) } }
        }
    }

    /// Whatever was printed last makes way for the next frames that say how far they are.
    func keepLast() {
        queue.async { [self] in leaving = last.flatMap { last in last.ink.picture().map { ($0, last.traceStrength) } } }
    }

    /// Gives all memory back.
    func clear() {
        queue.async { [self] in (buffers, last, leaving) = ([], nil, nil) }
    }

    // MARK: - On the queue

    static func plates(_ picture: any MovingPicture, scale: CGFloat) -> Plates? {
        guard let paper = InkBuffer(size: picture.size, scale: scale) else { return nil }
        let back = picture.back(displayScale: scale)
        paper.draw { context in
            picture.drawPaper(in: context)
            back?.draw(in: context)
        }
        let traces = picture.traces(displayScale: scale).flatMap { still -> InkBuffer? in
            let buffer = InkBuffer(size: picture.size, scale: scale)
            buffer?.draw { still.draw(in: $0) }
            return buffer
        }
        return Plates(paper: paper, traces: traces)
    }

    private func make(_ frame: Frame, scale: CGFloat) -> Print? {
        guard let buffer = freeBuffer(for: frame.picture.size, scale: scale) else { return nil }
        let strength = frame.picture.traceStrength(at: frame.time)
        guard let arrival = frame.arrival, let leaving else {
            leaving = nil
            buffer.draw { frame.draw(in: $0) }
            return kept(Print(ink: buffer, traceStrength: strength))
        }
        buffer.draw { context in Self.mix(leaving.picture, into: context, size: frame.picture.size, part: arrival) { frame.draw(in: $0) } }
        return kept(Print(ink: buffer, traceStrength: leaving.traceStrength + (strength - leaving.traceStrength) * arrival))
    }

    /// Adds up the two, so that what is on both is never paler on the way.
    private static func mix(_ old: CGImage, into context: CGContext, size: CGSize, part: Double, _ new: (CGContext) -> Void) {
        context.saveGState()
        context.setAlpha(1 - part)
        context.translateBy(x: 0, y: size.height)
        context.scaleBy(x: 1, y: -1)
        context.interpolationQuality = .none
        context.draw(old, in: CGRect(origin: .zero, size: size))
        context.restoreGState()
        context.setAlpha(part)
        context.setBlendMode(.plusLighter)
        context.beginTransparencyLayer(auxiliaryInfo: nil)
        context.setAlpha(1)
        context.setBlendMode(.normal)
        new(context)
        context.endTransparencyLayer()
    }

    private func kept(_ print: Print) -> Print {
        last = print
        return print
    }

    private func freeBuffer(for size: CGSize, scale: CGFloat) -> InkBuffer? {
        let pixels = CGSize(width: (size.width * scale).rounded(.up), height: (size.height * scale).rounded(.up))
        buffers = buffers.filter { $0.pixels == pixels }
        if let free = buffers.first(where: { $0 !== last?.ink && !$0.isShown }) {
            // To the end of the line, so that they really take turns.
            buffers = buffers.filter { $0 !== free } + [free]
            return free
        }
        guard buffers.count < Self.mostBuffers, let buffer = InkBuffer(size: size, scale: scale) else { return nil }
        buffers += [buffer]
        return buffer
    }
}
