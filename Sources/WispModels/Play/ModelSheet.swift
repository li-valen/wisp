import AppKit
import QuartzCore
import SwiftUI
import os

/// A model that one can turn, on clear ground. Drag to turn it, click a part for its name, and double click to put it back.
public struct ModelSheet: View {
    @ObservedObject private var desk: ModelDesk
    private let renderer: ModelRenderer

    public init(_ desk: ModelDesk, renderer: ModelRenderer) { (self.desk, self.renderer) = (desk, renderer) }

    public var body: some View {
        ZStack(alignment: .topLeading) {
            ModelSurface(desk: desk, renderer: renderer)
            if let lit = desk.lit { ModelName(lit.name, at: lit.place, for: lit.spot).allowsHitTesting(false).id(lit.id) }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(([desk.model.name] + desk.model.parts.map(\.name)).filter { !$0.isEmpty }.joined(separator: ". "))
        .accessibilityAddTraits(.isImage)
    }
}

private struct ModelSurface: NSViewRepresentable {
    let desk: ModelDesk
    let renderer: ModelRenderer

    func makeNSView(context: Context) -> ModelCanvas { ModelCanvas(desk, renderer) }
    func updateNSView(_ view: ModelCanvas, context: Context) {}
}

/// Draws a frame whenever something has changed, and none while everything is still.
@MainActor
final class ModelCanvas: NSView {
    private static let log = Logger(subsystem: "com.valen.wisp", category: "models")

    private let desk: ModelDesk
    private let renderer: ModelRenderer
    private let cast: ModelCast
    private var link: CADisplayLink?
    private var wasMoving = false
    private var paper: CAMetalLayer? { layer as? CAMetalLayer }

    init(_ desk: ModelDesk, _ renderer: ModelRenderer) {
        (self.desk, self.renderer) = (desk, renderer)
        cast = ModelCast(desk.model, on: renderer.device)
        super.init(frame: .zero)
        wantsLayer = true
        desk.onChange = { [weak self] in self?.wake() }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("ModelCanvas is only made in code") }

    override var isFlipped: Bool { true }
    /// A drag turns the model and does not move its paper.
    override var mouseDownCanMoveWindow: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func makeBackingLayer() -> CALayer {
        let layer = CAMetalLayer()
        (layer.device, layer.pixelFormat, layer.isOpaque) = (renderer.device, ModelRenderer.format, false)
        layer.colorspace = CGColorSpace(name: CGColorSpace.sRGB)
        return layer
    }

    override func layout() {
        super.layout()
        let scale = window?.backingScaleFactor ?? 2
        desk.size = bounds.size
        paper?.contentsScale = scale
        paper?.drawableSize = CGSize(width: bounds.width * scale, height: bounds.height * scale)
        wake()
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        link?.invalidate()
        link = window == nil ? nil : displayLink(target: self, selector: #selector(step))
        link?.add(to: .main, forMode: .common)
        wake()
    }

    private func wake() { link?.isPaused = false }

    @objc private func step() {
        if !frame() { Self.log.error("There was nothing to draw a model on") }
    }

    /// Draws it as it is now. Whether there was anything to draw it on.
    @discardableResult
    func frame() -> Bool {
        if desk.isMoving {
            wasMoving = true
            if desk.lit != nil { desk.moved() }
        } else {
            link?.isPaused = true  // this is the last frame of it
            if wasMoving { desk.settle() }
            wasMoving = false
        }
        guard let paper, paper.drawableSize.width > 0, let drawable = paper.nextDrawable(), let commands = renderer.commands() else { return false }
        do {
            try renderer.draw(cast, from: desk.view, pose: desk.pose, lit: desk.lit?.id, scale: paper.contentsScale, into: drawable.texture, with: commands)
        } catch {
            Self.log.error("A model could not be drawn: \(error)")
            return false
        }
        commands.present(drawable)
        commands.commit()
        return true
    }

    // MARK: - The hand

    private func place(_ event: NSEvent) -> CGPoint { convert(event.locationInWindow, from: nil) }
    override func mouseDown(with event: NSEvent) { desk.press(at: place(event)) }
    override func mouseDragged(with event: NSEvent) { desk.drag(to: place(event)) }
    override func mouseUp(with event: NSEvent) { desk.release(clicks: event.clickCount) }
}
