import SwiftUI
import WispCanvas

/// The name of a part, with a thin line to it. The name stays where it is while the model turns, and only its line goes along.
public struct ModelName: View {
    let name: String
    /// The part, and the middle of the name.
    let spot, place: CGPoint

    static let font = Font.system(size: 16, weight: .semibold, design: .serif)
    private static let dot: CGFloat = 2.6, gap: CGFloat = 5

    public init(_ name: String, at place: CGPoint, for spot: CGPoint) { (self.name, self.place, self.spot) = (name, place, spot) }

    public var body: some View {
        let box = Self.frame(of: name, at: place)
        let end = CGPoint(x: min(max(spot.x, box.minX), box.maxX), y: min(max(spot.y, box.minY), box.maxY))
        ZStack(alignment: .topLeading) {
            Path(PenStroke(along: [spot, end], pen: Pen(weight: 1.5, wobble: 0.5, entry: 0.8, exit: 0.5), seed: name).path).fill(CanvasTheme.light.ink.color)
            Circle().fill(CanvasTheme.light.ink.color).frame(width: Self.dot * 2, height: Self.dot * 2).position(spot)
            Text(name).font(Self.font).foregroundStyle(CanvasTheme.light.ink.color).fixedSize().position(place)
        }
    }

    /// The room that it takes.
    static func frame(of name: String, at place: CGPoint) -> CGRect {
        let size = (name as NSString).size(withAttributes: [.font: NSFont.systemFont(ofSize: 16, weight: .semibold)])
        return CGRect(x: place.x - size.width / 2 - gap, y: place.y - size.height / 2, width: size.width + gap * 2, height: size.height)
    }

    /// The nearest place beside the model where nothing of it lies.
    public static func place(for name: String, spot: CGPoint, in size: CGSize, isFree: (CGPoint) -> Bool) -> CGPoint {
        let (own, edge) = (frame(of: name, at: .zero).size, CGFloat(14))
        let room = CGRect(origin: .zero, size: size).insetBy(dx: own.width / 2 + edge, dy: own.height / 2 + edge)
        guard room.width > 0, room.height > 0 else { return CGPoint(x: size.width / 2, y: size.height / 2) }
        let places = stride(from: 0.0, through: 1, by: 0.05).flatMap { x in stride(from: 0.0, through: 1, by: 0.05).map { CGPoint(x: room.minX + room.width * x, y: room.minY + room.height * $0) } }
        let near = places.map { (place: $0, way: hypot($0.x - spot.x, ($0.y - spot.y) * 1.2)) }.filter { $0.way > own.width / 2 + 22 }.sorted { $0.way < $1.way }
        return near.first { isEmpty(frame(of: name, at: $0.place), isFree) }?.place ?? CGPoint(x: spot.x < size.width / 2 ? room.minX : room.maxX, y: room.minY)
    }

    private static func isEmpty(_ box: CGRect, _ isFree: (CGPoint) -> Bool) -> Bool {
        let box = box.insetBy(dx: -8, dy: -8)
        return stride(from: 0.0, through: 1, by: 0.125).allSatisfy { x in [0, 0.5, 1].allSatisfy { isFree(CGPoint(x: box.minX + box.width * x, y: box.minY + box.height * $0)) } }
    }
}
