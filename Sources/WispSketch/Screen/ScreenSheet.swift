import CoreGraphics
import Foundation
import WispCanvas
import WispVisuals

/// The notes on one screen, ready to be drawn. Make it off the main thread: pictures are only cut here, never scaled.
///
///     let sheet = ScreenSheet(notes, on: ScreenGround(size: screen, screenshot: picture)) { note, area in … }
///     ScreenNotesView(sheet)          // in a clear window that lets clicks through
///     sheet.zones                     // what other marks keep clear of
///     sheet.unseen                    // notes that could not be drawn
public struct ScreenSheet: Sendable {
    /// A piece of the drawing.
    enum Layer: @unchecked Sendable {
        case ink(InkMark)
        case picture(CGImage, CGRect, corner: CGFloat)
        /// Printed on the paper under it, so that white is the color of the paper.
        case words(CGImage, CGRect)
    }

    public let ground: ScreenGround
    /// Notes with nowhere to go, or without their picture. For Claude, with the next question.
    public let unseen: [ScreenNote]
    let plans: [ScreenPlan]
    let layers: [Layer]

    /// `picture` gives a picture of just this area, which is in points of the screen: as sharp as there is for `zoom`, an earlier one for `before`.
    public init(_ notes: [ScreenNote], on ground: ScreenGround, screen: Int = 1, picture: (ScreenNote, CGRect) -> CGImage? = { _, _ in nil }) {
        self.ground = ground
        var (plans, layers, unseen): ([ScreenPlan], [Layer], [ScreenNote]) = ([], [], [])
        for note in notes where note.screen == screen {
            let plan = ScreenPlan(note, on: ground.taking(plans.flatMap(\.zones)))
            let image = plan?.pictured.flatMap { picture(note, $0) }
            guard let plan, plan.pictured == nil || image != nil else {
                unseen.append(note)
                continue
            }
            layers += ScreenInk(plan: plan, seed: "note \(plans.count)", tint: ground.tint).layers(image)
            plans.append(plan)
        }
        (self.plans, self.layers, self.unseen) = (plans, layers, unseen)
    }

    /// The area that a zoom needs a sharp picture of, in points of the screen. Nil for every other note.
    public static func enlarged(by note: ScreenNote, on ground: ScreenGround) -> CGRect? {
        note.kind == .zoom ? ScreenPlan(note, on: ground)?.pictured : nil
    }

    public var isEmpty: Bool { plans.isEmpty }

    /// Whether everything around something on it is dim.
    public var isDark: Bool { !lights.isEmpty }

    /// Where something is that has to be seen.
    public var zones: [CGRect] { plans.flatMap(\.zones) }

    /// What the notes say, for VoiceOver.
    public var words: String { plans.map(\.note.label).filter { !$0.isEmpty }.joined(separator: ". ") }

    /// The areas that stay light. Everything else is dim. Empty without a spotlight.
    var lights: [CGRect] { plans.filter { $0.note.kind == .spotlight }.map(\.target) }

    /// In a context whose y axis points down.
    public func draw(in context: CGContext) {
        Dimming(lights, on: ground.bounds)?.draw(in: context)
        drawNotes(in: context)
    }

    func drawNotes(in context: CGContext) { layers.forEach { Self.draw($0, in: context) } }

    private static func draw(_ layer: Layer, in context: CGContext) {
        switch layer {
        case let .ink(mark): mark.draw(in: context)
        case let .picture(image, frame, corner): draw(image, frame, corner: corner, .normal, in: context)
        case let .words(image, frame): draw(image, frame, corner: 4, .multiply, in: context)
        }
    }

    private static func draw(_ image: CGImage, _ frame: CGRect, corner: CGFloat, _ blend: CGBlendMode, in context: CGContext) {
        context.saveGState()
        context.addPath(NodeShape.rounded(radius: corner).path(in: frame))
        context.clip()
        context.interpolationQuality = .high
        context.setBlendMode(blend)
        context.translateBy(x: frame.minX, y: frame.maxY)
        context.scaleBy(x: 1, y: -1)
        context.draw(image, in: CGRect(origin: .zero, size: frame.size))
        context.restoreGState()
    }
}

extension ScreenSheet: Equatable {
    /// The pictures in it are taken for its notes, so the same notes are the same sheet.
    public static func == (first: ScreenSheet, second: ScreenSheet) -> Bool {
        first.plans.map(\.note) == second.plans.map(\.note) && first.unseen == second.unseen && first.ground.size == second.ground.size
    }
}

/// The dark around the spotlights. The page can still be read in it, and it begins softly, without a line.
struct Dimming {
    private static let strength = 0.28
    private static let steps = 14
    private static let edge: CGFloat = 1.6
    /// The light is not cut with a ruler.
    private static let cut = StageStroke.Grip(weight: 1, wobble: 2.4)
    static let ink = CanvasTheme.brandPlum

    let lights: [CGRect]
    let bounds: CGRect

    init?(_ lights: [CGRect], on bounds: CGRect) {
        guard !lights.isEmpty else { return nil }
        (self.lights, self.bounds) = (lights, bounds)
    }

    /// How dark it is where no light reaches.
    var full: InkColor { Self.ink.opacity(Self.strength) }

    /// Around all of the edges. Outside of it everything is as dark as it gets.
    var near: CGRect {
        let reach = -(CGFloat(Self.steps) * Self.edge + 6)
        return lights.reduce(CGRect.null) { $0.union($1) }.insetBy(dx: reach, dy: reach).integral.intersection(bounds)
    }

    /// Four plain areas around `near`, which cost nothing to show.
    var far: [CGRect] {
        [
            CGRect(x: bounds.minX, y: bounds.minY, width: bounds.width, height: near.minY - bounds.minY),
            CGRect(x: bounds.minX, y: near.maxY, width: bounds.width, height: bounds.maxY - near.maxY),
            CGRect(x: bounds.minX, y: near.minY, width: near.minX - bounds.minX, height: near.height),
            CGRect(x: near.maxX, y: near.minY, width: bounds.maxX - near.maxX, height: near.height),
        ].filter { $0.width > 0 && $0.height > 0 }
    }

    func draw(in context: CGContext) {
        context.setFillColor(full.cgColor)
        far.forEach { context.fill($0) }
        drawNear(in: context)
    }

    /// As dark as everything else, with the light taken out of it in many thin rings. So there is no seam and no step to be seen.
    func drawNear(in context: CGContext) {
        context.saveGState()
        context.clip(to: near)
        context.beginTransparencyLayer(in: near, auxiliaryInfo: nil)
        context.setFillColor(full.cgColor)
        context.fill(near)
        context.setBlendMode(.destinationOut)
        // What is left after a ring is this part of what was there, so that the dark ends smoothly on both sides.
        for step in (0 ..< Self.steps).reversed() {
            let (outer, inner) = (Self.dark(step + 1), Self.dark(step))
            context.setFillColor(CGColor(gray: 0, alpha: outer > 0 ? 1 - inner / outer : 1))
            context.addPath(holes(wider: CGFloat(step) * Self.edge))
            context.fillPath()
        }
        context.endTransparencyLayer()
        context.restoreGState()
    }

    /// From 0 in the light to 1 in the dark.
    private static func dark(_ step: Int) -> CGFloat {
        let part = CGFloat(step) / CGFloat(steps)
        return part * part * (3 - 2 * part)
    }

    private func holes(wider air: CGFloat) -> CGPath {
        lights.reduce(CGMutablePath() as CGPath) { path, light in
            path.union(CGPath.ring(Self.edge(of: light, wider: air)))
        }
    }

    /// The same cut a little further out, for the next step and for the line of the pen.
    static func edge(of light: CGRect, wider air: CGFloat) -> [CGPoint] {
        let frame = light.insetBy(dx: -air, dy: -air)
        let ring = Route.box(frame.minX, frame.minY, frame.width, frame.height, corner(of: light) + air).map { CGPoint(x: $0.x, y: $0.y) }
        return Array(StageStroke.loop(ring, cut, seed: "light").course.dropLast(2))
    }

    static func corner(of light: CGRect) -> CGFloat { min(16, min(light.width, light.height) * 0.36) }
}
