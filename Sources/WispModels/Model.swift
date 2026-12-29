import WispCanvas
import simd

/// Something that one can turn: parts with names, each built of solids.
public struct Model: Sendable {
    public let name: String
    public let parts: [ModelPart]
    /// From where it is seen at first.
    public let view: Viewpoint
    /// The height of the ground that it stands on. Nil for something that stands on nothing.
    public let ground: Float?
    /// How large it is on its paper. 1 leaves room for every way that it can turn.
    let zoom: Float
    /// What can be moved, see `ModelPose`.
    public let handles: [String]
    /// How far it reaches from its middle.
    let reach: Float
    private let room: ModelRoom
    /// What it takes more when it is taken apart, and when one of its handles is moved all the way.
    private let apart: ModelRoom, moved: [String: ModelRoom]

    public init(_ name: String, seenFrom view: Viewpoint, ground: Float? = nil, zoom: Float = 1, handles: [String] = [], parts: [ModelPart]) {
        (self.name, self.view, self.ground, self.zoom, self.handles, self.parts) = (name, view, ground, zoom, handles, parts)
        let whole = ModelRoom(parts, in: .rest)
        (room, reach) = (whole, whole.reach)
        apart = ModelRoom(parts, in: ModelPose(apart: 1)) - whole
        moved = Dictionary(uniqueKeysWithValues: handles.map { ($0, ModelRoom(parts, in: ModelPose(handles: [$0: 1])) - whole) })
    }

    /// The room that it takes in a pose. So a picture gets smaller as the parts go away from each other, and none of them leaves the paper.
    func room(in pose: ModelPose) -> ModelRoom {
        moved.reduce(room + apart * Float(pose.apart)) { $0 + $1.value * pose[$1.key] }
    }

    /// Everything that is called the same as this part: all pins, and not one of them.
    func kin(of id: String?) -> Set<String> {
        guard let part = parts.first(where: { $0.id == id }) else { return [] }
        return part.name.isEmpty ? [part.id] : Set(parts.filter { $0.name == part.name }.map(\.id))
    }

    /// How many triangles it has.
    public var faces: Int { parts.reduce(0) { $0 + $1.solid.mesh.faces.count } }
}

/// The room around the upright axis of a model.
struct ModelRoom: Sendable {
    var center: Place
    /// How far it reaches around its axis, how high it is, and how far it reaches from its middle.
    var girth, height, reach: Float

    init(_ parts: [ModelPart], in pose: ModelPose) {
        let places = parts.flatMap { part in part.solid.mesh.corners.map { part.place(in: pose).point($0.place) } }
        let low = places.reduce(Place(repeating: .infinity), simd_min), high = places.reduce(Place(repeating: -.infinity), simd_max)
        let center = places.isEmpty ? .zero : (low + high) / 2
        self.center = center
        girth = max(places.reduce(0) { max($0, simd_length(SIMD2($1.x - center.x, $1.z - center.z))) }, 1e-3)
        height = places.isEmpty ? 1e-3 : max(high.y - low.y, 1e-3)
        reach = max(places.reduce(0) { max($0, simd_distance($1, center)) }, 1e-3)
    }

    private init(_ center: Place, _ girth: Float, _ height: Float, _ reach: Float) { (self.center, self.girth, self.height, self.reach) = (center, girth, height, reach) }

    static func + (a: ModelRoom, b: ModelRoom) -> ModelRoom { ModelRoom(a.center + b.center, a.girth + b.girth, a.height + b.height, a.reach + b.reach) }
    static func - (a: ModelRoom, b: ModelRoom) -> ModelRoom { a + b * -1 }
    static func * (a: ModelRoom, part: Float) -> ModelRoom { ModelRoom(a.center * part, a.girth * part, a.height * part, a.reach * part) }
}

/// What a person would call one thing. It moves as one.
public struct ModelPart: Sendable, Identifiable {
    public let id: String
    /// Empty if there is nothing to say about it.
    public let name: String
    public let paint: ModelPaint
    let solid: Solid
    /// Where it goes when somebody takes the model apart.
    let apart: Place
    /// Where it is in a pose, on top of that.
    private let moves: @Sendable (ModelPose) -> Placement

    public init(
        _ id: String, _ name: String = "", _ paint: ModelPaint, apart: Place = .zero, moves: @escaping @Sendable (ModelPose) -> Placement = { _ in .none }, _ solids: [Solid]
    ) {
        (self.id, self.name, self.paint, self.apart, self.moves, solid) = (id, name, paint, apart, moves, .all(solids))
    }

    /// See `StrokeCorner.lit`.
    func tone(isLit: Bool) -> Float { paint.isLight ? 2 : isLit ? 1 : 0 }

    func place(in pose: ModelPose) -> Placement { moves(pose).then(.shifted(apart * Float(pose.apart))) }
}

/// How the parts stand to each other.
public struct ModelPose: Equatable, Sendable {
    /// 0 is whole, and 1 is taken apart.
    public var apart: Double
    /// What a model itself says can move, such as its key, from 0 to 1.
    public var handles: [String: Double]

    public init(apart: Double = 0, handles: [String: Double] = [:]) { (self.apart, self.handles) = (apart, handles) }

    public static let rest = ModelPose()
    public subscript(handle: String) -> Float { Float(handles[handle] ?? 0) }
}

/// The colors a part is washed with. The pen is the same for all.
public struct ModelPaint: Equatable, Sendable {
    /// In the light, beside it, and in the shade.
    let light, half, shade: InkColor
    /// Where it is cut open.
    let cut: InkColor
    /// How much of what lies behind it is covered, from 0 to 1. Whatever is under 1 is glass.
    var cover: Double = 1
    /// Its lines are coral, for what goes through a model and is no part of it, such as light.
    var isLight = false
    /// How much the pen shades it, above 0 and up to 1.
    var hatching: Double = 1

    /// With less shading by the pen, where its lines would say something of their own.
    public func calmer(_ hatching: Double) -> ModelPaint {
        var paint = self
        paint.hatching = hatching
        return paint
    }

    private static let theme = CanvasTheme.light

    /// A marker of the boards, laid on thinly in the light and twice in the shade.
    private static func wash(_ tint: InkColor, light: Double, half: Double, dusk: Double, cut: Double) -> ModelPaint {
        ModelPaint(
            light: tint.opacity(light).over(theme.card), half: tint.opacity(half).over(theme.card), shade: tint.mixed(with: theme.softInk, by: dusk),
            cut: tint.opacity(cut).over(theme.card)
        )
    }

    /// Bare paper.
    public static let paper = wash(InkColor(0xE9D3C4), light: 0.12, half: 0.5, dusk: 0.16, cut: 0.3)
    public static let coral = wash(theme.coral.tint, light: 0.62, half: 0.86, dusk: 0.24, cut: 0.5)
    /// One looks through it.
    public static let glass = ModelPaint(light: theme.card, half: theme.lilac.tint, shade: theme.lilac.tint, cut: theme.lilac.tint.opacity(0.4).over(theme.card), cover: 0.3)
    /// A ray, or the way that something goes.
    public static let ray = ModelPaint(light: theme.accent, half: theme.accent, shade: theme.accent, cut: theme.accent, isLight: true)
    public static let sage = wash(theme.sage.tint, light: 0.5, half: 0.86, dusk: 0.28, cut: 0.5)
    public static let lilac = wash(theme.lilac.tint, light: 0.42, half: 0.86, dusk: 0.3, cut: 0.5)
    public static let apricot = wash(theme.apricot.tint, light: 0.5, half: 0.9, dusk: 0.28, cut: 0.6)
}
