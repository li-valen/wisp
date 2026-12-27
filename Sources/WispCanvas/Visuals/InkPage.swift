import CoreGraphics
import SwiftUI

/// The sheet of paper that a stage lies on: the engine's own, with its title and its margins. Its size never changes.
public struct InkPage: Equatable, Sendable {
    public let size: CGSize
    public let title: String
    /// What is left for the picture, under the title and above `foot`.
    public let area: CGRect
    /// A strip along the bottom for a caption and the controls. It is there from the start, so nothing moves when they appear.
    public let foot: CGRect

    private static let footHeight: CGFloat = 30
    private static let footGap: CGFloat = 6

    public init(size: CGSize, title: String, hasFoot: Bool = true) {
        let page = Page(size: size, title: title)
        (self.size, self.title) = (size, title)
        guard hasFoot, page.area.height > Self.footHeight * 3 else {
            (area, foot) = (page.area, .zero)
            return
        }
        // The margin under the picture is already air, so the strip takes half of it.
        let bottom = size.height - Page.margin(for: size) / 2
        foot = CGRect(x: page.area.minX, y: bottom - Self.footHeight, width: page.area.width, height: Self.footHeight)
        area = CGRect(x: page.area.minX, y: page.area.minY, width: page.area.width, height: foot.minY - Self.footGap - page.area.minY)
    }

    /// The engine's board with nothing on it but the title, for `BoardView`.
    public var sheet: LaidOutBoard { MathSheet.paper(title: title, size: size, room: size) }

    /// Paper and title without a window, for a film or a picture. The y axis of the context points down.
    public func draw(in context: CGContext, theme: CanvasTheme) {
        let edge = CGPath(
            roundedRect: CGRect(origin: .zero, size: size), cornerWidth: CanvasTheme.cornerRadius, cornerHeight: CanvasTheme.cornerRadius, transform: nil
        )
        context.saveGState()
        context.addPath(edge)
        context.clip()
        let colors = [theme.paper.cgColor, theme.paperShade.cgColor] as CFArray
        if let shade = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: colors, locations: nil) {
            context.drawLinearGradient(shade, start: .zero, end: CGPoint(x: size.width, y: size.height), options: [])
        } else {
            context.setFillColor(theme.paper.cgColor)
            context.fill(CGRect(origin: .zero, size: size))
        }
        context.restoreGState()
        context.setStrokeColor(theme.paperEdge.cgColor)
        context.addPath(edge)
        context.strokePath()
        sheet.elements(theme).forEach { $0.draw(in: context, .init()) }
    }
}

/// A still picture of ink, for layers that do not change while something else moves.
public struct InkStill: @unchecked Sendable {
    public let image: CGImage
    /// Where it goes, in points. It covers only what has ink on it.
    public let frame: CGRect

    /// Nil when there is nothing to draw. Safe on any thread.
    public init?(of marks: [InkMark], in size: CGSize, displayScale: CGFloat) {
        let element = InkElement(key: .plot, frame: CGRect(origin: .zero, size: size), parts: marks.map(\.part))
        guard let picture = InkPicture(of: [element], in: size, displayScale: displayScale) else { return nil }
        (image, frame) = (picture.image, picture.frame)
    }
}

/// What a still stage shows, in the colors of one paper.
public protocol InkScene: Equatable, Sendable {
    func groups(_ theme: CanvasTheme) -> [InkGroup]
}

/// A still stage, drawn by the engine's own stage hand: new things are inked in where they belong, things that are gone fade,
/// nothing glides, and at rest it is one picture that costs nothing.
public struct InkSceneView<Scene: InkScene>: View {
    private struct Source: InkSource {
        let scene: Scene
        let size: CGSize

        func elements(_ theme: CanvasTheme) -> [InkElement] {
            // One frame for all of them: what does not change its frame does not move.
            let frame = CGRect(origin: .zero, size: size)
            return scene.groups(theme).map { InkElement(key: .node($0.id), frame: frame, settles: true, parts: $0.marks.map(\.part)) }
        }
    }

    private let scene: Scene
    private let theme: CanvasTheme
    private let size: CGSize
    private let progress: Double?

    /// `theme` is that of the paper under it. `progress` is a fixed moment of every arrival, for a still picture. Nil plays it live.
    public init(_ scene: Scene, theme: CanvasTheme = .light, size: CGSize, progress: Double? = nil) {
        (self.scene, self.theme, self.size, self.progress) = (scene, theme, size, progress)
    }

    public var body: some View {
        InkStage(source: Source(scene: scene, size: size), theme: theme, size: size, progress: progress)
            .frame(width: size.width, height: size.height)
            .allowsHitTesting(false)
    }
}
