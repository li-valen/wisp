import CoreGraphics
import Metal
import WispCanvas
import os
import simd

/// Draws models with the pen of the boards. Making one compiles the shaders, which takes a moment, so keep it, and make it off the main thread.
public final class ModelRenderer: @unchecked Sendable {
    public enum Failure: Error { case noMetal, noPicture }

    static let format = MTLPixelFormat.bgra8Unorm
    private static let knownFormat = MTLPixelFormat.rg32Float, fallenFormat = MTLPixelFormat.r8Unorm, depthFormat = MTLPixelFormat.depth32Float
    private static let samples = 4

    let device: MTLDevice
    private let queue: MTLCommandQueue
    private let near, fallen, shadow, paint, stroke: MTLRenderPipelineState
    private let nearest, beyond, unasked: MTLDepthStencilState

    public init(device: MTLDevice? = MTLCreateSystemDefaultDevice()) throws {
        guard let device, let queue = device.makeCommandQueue() else { throw Failure.noMetal }
        (self.device, self.queue) = (device, queue)
        let library = try device.makeLibrary(source: ModelShaders.source, options: nil)
        func pipeline(_ vertex: String, _ fragment: String, format: MTLPixelFormat = ModelRenderer.format, samples: Int = ModelRenderer.samples, blends: Bool = false) throws -> MTLRenderPipelineState {
            let form = MTLRenderPipelineDescriptor()
            (form.vertexFunction, form.fragmentFunction) = (library.makeFunction(name: vertex), library.makeFunction(name: fragment))
            (form.rasterSampleCount, form.depthAttachmentPixelFormat) = (samples, Self.depthFormat)
            let color = form.colorAttachments[0]!
            (color.pixelFormat, color.isBlendingEnabled) = (format, blends)
            (color.sourceRGBBlendFactor, color.sourceAlphaBlendFactor) = (.one, .one)
            (color.destinationRGBBlendFactor, color.destinationAlphaBlendFactor) = (.oneMinusSourceAlpha, .oneMinusSourceAlpha)
            return try device.makeRenderPipelineState(descriptor: form)
        }
        near = try pipeline("skin", "near", format: Self.knownFormat, samples: 1)
        fallen = try pipeline("fallen", "mark", format: Self.fallenFormat, samples: 1)
        shadow = try pipeline("sheet", "shadow", blends: true)
        paint = try pipeline("skin", "paint", blends: true)
        stroke = try pipeline("ribbon", "stroke", blends: true)
        func depth(_ compares: MTLCompareFunction, writes: Bool) throws -> MTLDepthStencilState {
            let form = MTLDepthStencilDescriptor()
            (form.depthCompareFunction, form.isDepthWriteEnabled) = (compares, writes)
            guard let state = device.makeDepthStencilState(descriptor: form) else { throw Failure.noMetal }
            return state
        }
        (nearest, beyond, unasked) = (try depth(.less, writes: true), try depth(.less, writes: false), try depth(.always, writes: false))
    }

    // MARK: - A picture

    /// One picture on clear ground, with `scale` pixels for each point.
    public func image(of model: Model, from view: Viewpoint? = nil, pose: ModelPose = .rest, lit: String? = nil, size: CGSize, scale: CGFloat = 2) throws -> CGImage {
        let (width, height) = (Int((size.width * scale).rounded()), Int((size.height * scale).rounded()))
        guard let target = texture(Self.format, width, height, storage: .shared), let commands = queue.makeCommandBuffer() else { throw Failure.noPicture }
        try draw(ModelCast(model, on: device), from: view ?? model.view, pose: pose, lit: lit, scale: scale, into: target, with: commands)
        commands.commit()
        commands.waitUntilCompleted()
        var bytes = [UInt8](repeating: 0, count: width * height * 4)
        target.getBytes(&bytes, bytesPerRow: width * 4, from: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0)
        let info = CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.premultipliedFirst.rawValue
        guard let provider = CGDataProvider(data: Data(bytes) as CFData), let space = CGColorSpace(name: CGColorSpace.sRGB), let image = CGImage(
            width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4, space: space, bitmapInfo: CGBitmapInfo(rawValue: info),
            provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent
        ) else { throw Failure.noPicture }
        return image
    }

    /// How long a frame takes while a model turns: until the picture is ordered, and until it is there. For `ModelShots --time`.
    public func times(of model: Model, frames: Int, size: CGSize, scale: CGFloat, by clock: ContinuousClock) throws -> (mac: Duration, whole: Duration) {
        let cast = ModelCast(model, on: device)
        guard let target = texture(Self.format, Int(size.width * scale), Int(size.height * scale)) else { throw Failure.noPicture }
        let times = try (0 ..< frames).map { frame -> (Duration, Duration) in
            guard let commands = commands() else { throw Failure.noPicture }
            let start = clock.now, view = Viewpoint(yaw: Double(frame) * 360 / Double(frames), pitch: model.view.pitch)
            try draw(cast, from: view, pose: .rest, lit: nil, scale: scale, into: target, with: commands)
            commands.commit()
            let ordered = clock.now
            commands.waitUntilCompleted()
            return (start.duration(to: ordered), start.duration(to: clock.now))
        }
        return (times.map(\.0).sorted()[frames / 2], times.map(\.1).sorted()[frames / 2])
    }

    // MARK: - A frame

    func commands() -> MTLCommandBuffer? { queue.makeCommandBuffer() }

    func draw(_ cast: ModelCast, from view: Viewpoint, pose: ModelPose, lit: String?, scale: CGFloat, into target: MTLTexture, with commands: MTLCommandBuffer) throws {
        let size = CGSize(width: target.width, height: target.height), lens = Lens(cast.model, from: view, pose: pose, size: size)
        let parts = cast.posed(pose), kin = cast.model.kin(of: lit), sheets = try sheets(target.width, target.height)
        var eye = ViewValues(lens, cast.model, size: size, scale: Float(scale), isLit: lit != nil)
        let looks = zip(cast.model.parts, parts).enumerated().map { PartValues($1.0, $1.1.placement, number: $0, isLit: kin.contains($1.0.id)) }
        var corners: [StrokeCorner] = []
        let maker = StrokeMaker(lens: lens, scale: Float(scale), reach: cast.model.reach)
        for (number, part) in parts.enumerated() { maker.strokes(of: part, number: number, tone: cast.model.parts[number].tone(isLit: kin.contains(cast.model.parts[number].id)), into: &corners) }

        try look(at: cast, &eye, looks, sheets, commands)
        let hasShadow = cast.model.ground != nil && view.pitch > 0
        if hasShadow { try fall(of: cast, &eye, looks, sheets, commands) }

        let form = MTLRenderPassDescriptor()
        (form.colorAttachments[0].texture, form.colorAttachments[0].resolveTexture) = (sheets.paper, target)
        (form.colorAttachments[0].loadAction, form.colorAttachments[0].storeAction) = (.clear, .multisampleResolve)
        form.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 0)
        (form.depthAttachment.texture, form.depthAttachment.loadAction, form.depthAttachment.storeAction) = (sheets.depth, .clear, .dontCare)
        try pass(form, commands) { pen in
            if hasShadow {
                pen.setRenderPipelineState(shadow)
                pen.setDepthStencilState(unasked)
                pen.setFragmentBytes(&eye, length: MemoryLayout<ViewValues>.stride, index: 1)
                pen.setFragmentTexture(sheets.fallen, index: 0)
                pen.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
            }
            pen.setFragmentTexture(sheets.known, index: 0)
            pen.setRenderPipelineState(paint)
            pen.setDepthStencilState(nearest)
            surfaces(cast, &eye, looks, with: pen, where: { !$0.isGlass })
            pen.setDepthStencilState(beyond)
            surfaces(cast, &eye, looks, with: pen, where: \.isGlass)
            guard !corners.isEmpty, let ribbons = device.makeBuffer(bytes: corners, length: MemoryLayout<StrokeCorner>.stride * corners.count) else { return }
            pen.setRenderPipelineState(stroke)
            pen.setDepthStencilState(unasked)
            pen.setVertexBuffer(ribbons, offset: 0, index: 0)
            pen.setVertexTexture(sheets.known, index: 0)
            pen.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: corners.count)
        }
    }

    /// Which part is where and how far away.
    private func look(at cast: ModelCast, _ eye: inout ViewValues, _ looks: [PartValues], _ sheets: Sheets, _ commands: MTLCommandBuffer) throws {
        let form = MTLRenderPassDescriptor()
        form.colorAttachments[0].texture = sheets.known
        form.colorAttachments[0].loadAction = .clear
        form.colorAttachments[0].storeAction = .store
        form.colorAttachments[0].clearColor = MTLClearColor(red: 1e9, green: -1, blue: 0, alpha: 0)
        (form.depthAttachment.texture, form.depthAttachment.loadAction, form.depthAttachment.storeAction) = (sheets.knownDepth, .clear, .dontCare)
        try pass(form, commands) { pen in
            pen.setRenderPipelineState(near)
            pen.setDepthStencilState(nearest)
            surfaces(cast, &eye, looks, with: pen, where: { !$0.isGlass })
        }
    }

    /// Where the shadow is, on a sheet of its own.
    private func fall(of cast: ModelCast, _ eye: inout ViewValues, _ looks: [PartValues], _ sheets: Sheets, _ commands: MTLCommandBuffer) throws {
        let form = MTLRenderPassDescriptor()
        (form.colorAttachments[0].texture, form.colorAttachments[0].loadAction, form.colorAttachments[0].storeAction) = (sheets.fallen, .clear, .store)
        (form.depthAttachment.texture, form.depthAttachment.loadAction, form.depthAttachment.storeAction) = (sheets.knownDepth, .clear, .dontCare)
        try pass(form, commands) { pen in
            pen.setRenderPipelineState(fallen)
            pen.setDepthStencilState(unasked)
            surfaces(cast, &eye, looks, with: pen)
        }
    }

    private func pass(_ form: MTLRenderPassDescriptor, _ commands: MTLCommandBuffer, _ draw: (MTLRenderCommandEncoder) -> Void) throws {
        guard let pen = commands.makeRenderCommandEncoder(descriptor: form) else { throw Failure.noPicture }
        pen.setFrontFacing(.counterClockwise)
        draw(pen)
        pen.endEncoding()
    }

    private func surfaces(_ cast: ModelCast, _ view: inout ViewValues, _ looks: [PartValues], with pen: MTLRenderCommandEncoder, where isMeant: (PartValues) -> Bool = { _ in true }) {
        guard let corners = cast.corners, let faces = cast.faces else { return }
        pen.setVertexBuffer(corners, offset: 0, index: 0)
        pen.setVertexBytes(&view, length: MemoryLayout<ViewValues>.stride, index: 1)
        pen.setFragmentBytes(&view, length: MemoryLayout<ViewValues>.stride, index: 1)
        for (range, look) in zip(cast.ranges, looks) where !range.isEmpty && isMeant(look) {
            var look = look
            pen.setVertexBytes(&look, length: MemoryLayout<PartValues>.stride, index: 2)
            pen.setFragmentBytes(&look, length: MemoryLayout<PartValues>.stride, index: 2)
            pen.drawIndexedPrimitives(type: .triangle, indexCount: range.count, indexType: .uint32, indexBuffer: faces, indexBufferOffset: range.lowerBound * 4)
        }
    }

    // MARK: - What is drawn on

    private struct Sheets { let known, fallen, knownDepth, paper, depth: MTLTexture }
    private let kept = OSAllocatedUnfairLock<Sheets?>(uncheckedState: nil)

    private func sheets(_ width: Int, _ height: Int) throws -> Sheets {
        if let kept = kept.withLockUnchecked({ $0 }), kept.known.width == width, kept.known.height == height { return kept }
        guard let known = texture(Self.knownFormat, width, height), let fallen = texture(Self.fallenFormat, width, height), let knownDepth = texture(Self.depthFormat, width, height),
              let paper = texture(Self.format, width, height, samples: Self.samples), let depth = texture(Self.depthFormat, width, height, samples: Self.samples)
        else { throw Failure.noPicture }
        let sheets = Sheets(known: known, fallen: fallen, knownDepth: knownDepth, paper: paper, depth: depth)
        kept.withLockUnchecked { $0 = sheets }
        return sheets
    }

    private func texture(_ format: MTLPixelFormat, _ width: Int, _ height: Int, samples: Int = 1, storage: MTLStorageMode = .private) -> MTLTexture? {
        guard width > 0, height > 0 else { return nil }
        let form = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: format, width: width, height: height, mipmapped: false)
        (form.usage, form.storageMode, form.sampleCount) = ([.renderTarget, .shaderRead], storage, samples)
        form.textureType = samples > 1 ? .type2DMultisample : .type2D
        return device.makeTexture(descriptor: form)
    }
}

// MARK: - What the shaders get

/// The same layout as `View` in the shaders.
private struct ViewValues {
    var right, up, back, center, frame, measure, sun, ink, softInk, accent, paper: SIMD4<Float>

    init(_ lens: Lens, _ model: Model, size: CGSize, scale: Float, isLit: Bool) {
        (right, up, back, center) = (SIMD4(lens.right, min(1, lens.back.y * 7)), SIMD4(lens.up, 0), SIMD4(lens.back, 0), SIMD4(lens.center, lens.distance))
        frame = SIMD4(lens.middle.x, lens.middle.y, Float(size.width), Float(size.height))
        measure = SIMD4(lens.focus, scale, model.reach, isLit ? 1 : 0)
        // It turns with whoever looks, like the light on the form itself.
        let forward = simd_normalize(Place(lens.back.x, 0, lens.back.z) + Place(0, 0, 1e-6))
        sun = SIMD4(simd_normalize(lens.right * -0.42 + Place(0, 1, 0) + forward * 0.3), model.ground ?? 0)
        let theme = CanvasTheme.light
        (ink, softInk, accent, paper) = (theme.ink.values, theme.softInk.values, theme.accent.values, theme.paper.values)
    }
}

/// The same layout as `Part` in the shaders.
private struct PartValues {
    var x, y, z, shift, light, half, shade, cut, traits: SIMD4<Float>
    var isGlass: Bool { traits.w < 1 }

    init(_ part: ModelPart, _ placement: Placement, number: Int, isLit: Bool) {
        x = SIMD4(placement.direction(Place(1, 0, 0)), 0)
        y = SIMD4(placement.direction(Place(0, 1, 0)), 0)
        z = SIMD4(placement.direction(Place(0, 0, 1)), 0)
        shift = SIMD4(placement.shift, 0)
        let paint = isLit ? ModelPaint.coral : part.paint
        (light, half, shade, cut) = (paint.light.values, paint.half.values, paint.shade.values, paint.cut.values)
        traits = SIMD4(Float(number), isLit ? 1 : 0, part.paint.isLight ? 0 : Float(part.paint.hatching), Float(part.paint.cover))
    }
}

private extension InkColor {
    var values: SIMD4<Float> { SIMD4(Float(red), Float(green), Float(blue), Float(alpha)) }
}
