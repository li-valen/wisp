import CoreGraphics
import WispCanvas
import WispVisuals

/// A picture that is written in one word, where a stamp has its name:
///
///     @put s stamp (1,2,3)(4,5) 0,0 5              where a permutation sends each number
///     @put c stamp z12/4 0,0 5                     the cosets of a subgroup, also d4/r2, s4/v4, s\d4
///     @put g stamp d4 0,0 5                        every symmetry of a polygon
///     @put T stamp space:[1,0,0;0,1,0;0,0,0]b(1,2,2) 0,0 5     what a matrix does to space
///
/// `@move trace s` shows how it comes about: the numbers walk, the polygons turn, one coset grows out of the other, the matrix moves space.
/// How far the pen has come is how much of that is done, so the whole picture is there without a step.
protocol WrittenDrawing: Sendable {
    /// In points. The place of the stamp is its middle.
    var size: CGSize { get }
    func marks(around middle: CGPoint, _ figure: Figure, _ brush: Brush) -> [InkMark]
}

/// The color of things that belong together. The four markers, and what they give when two of them are mixed.
struct Hue {
    let tint: InkColor
    /// Dark enough for lines and words.
    let ink: InkColor

    static func number(_ index: Int, _ theme: CanvasTheme) -> Hue {
        let own = [theme.coral, theme.sage, theme.lilac, theme.apricot]
        guard index >= own.count else { return Hue(tint: own[index].tint, ink: own[index].ink) }
        let pair = [(0, 2), (1, 2), (1, 3), (0, 3)][index % own.count]
        let (first, second) = (own[pair.0], own[pair.1])
        let pale = index >= own.count * 2 ? 0.45 : 0
        return Hue(tint: first.tint.mixed(with: second.tint, by: 0.5).mixed(with: theme.paper, by: pale), ink: first.ink.mixed(with: second.ink, by: 0.5))
    }
}

extension CGPoint {
    static func + (point: CGPoint, way: CGVector) -> CGPoint { CGPoint(x: point.x + way.dx, y: point.y + way.dy) }
    func mixed(with other: CGPoint, by part: CGFloat) -> CGPoint { CGPoint(x: x + (other.x - x) * part, y: y + (other.y - y) * part) }
}

extension InkWords {
    /// With its middle at a place.
    func mark(at middle: CGPoint, _ color: InkColor) -> InkMark { .words(self, at: CGPoint(x: middle.x - size.width / 2, y: middle.y - size.height / 2), color) }
}

/// A number on a colored disc.
struct Token {
    static let radius: CGFloat = 15
    let words: InkWords
    let fill: InkColor
    let ink: InkColor
    var radius: CGFloat = Token.radius
    let seed: String

    func marks(at place: CGPoint) -> [InkMark] {
        let ring = (0 ..< 32).map { index -> CGPoint in
            let angle = CGFloat(index) / 32 * 2 * .pi - .pi / 2
            return CGPoint(x: place.x + radius * cos(angle), y: place.y + radius * sin(angle))
        }
        return [.fill(.disc(place, radius), fill), .pen(.loop(ring, Self.grip, seed: seed), ink), words.mark(at: place, ink)]
    }

    private static let grip = StageStroke.Grip(weight: 1.6, wobble: 0.6, entry: 0.6, exit: 0.4)
}
