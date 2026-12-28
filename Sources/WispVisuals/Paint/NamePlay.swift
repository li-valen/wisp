import CoreGraphics
import WispCanvas

/// Where names stand while their things move. Two names that keep clear of each other in the finished picture can meet on the way, and a curve can run
/// through its own name. So the whole way is looked at first: a name takes the side on which it is least in the way, and where no side is free it is
/// gone for a moment.
struct NamePlay: Sendable {
    private enum Metrics {
        static let samples = 12
        /// Up to this much a name may touch something, and above the second one it is better not to see it.
        static let fine: CGFloat = 110, most: CGFloat = 190
    }

    private struct Way: Sendable {
        let seat: NamePlan.Seat
        /// How much of the name is there, at even times over the play.
        let strengths: [Double]
    }

    private struct Moment {
        let figures: [String: Figure]
        let ink: InkMap
        var names: [CGRect]
    }

    private let still: [String: NamePlan.Seat]
    private let length: Double
    private var ways: [String: Way] = [:]

    init(_ reel: Reel, _ painting: Painting, _ sheet: NameSheet, ink: [String: [InkMark]]) {
        (still, length) = (sheet.plan.seats, reel.length)
        let moving = sheet.tags.filter { reel.runners.contains($0.figure) && still[$0.id]?.isOnPicture == true }
        guard !moving.isEmpty, reel.length > 0 else { return }
        let resting = sheet.tags.filter { !reel.runners.contains($0.figure) && still[$0.id]?.isOnPicture == true }.compactMap { sheet.plan.frames[$0.id] }
        let fixed = InkMap(reel.still.figures.filter { !reel.movers.contains($0.id) && !$0.isGrid }.flatMap { ink[$0.id] ?? [] })
        let bodies = reel.still.figures.filter { !reel.movers.contains($0.id) }.compactMap { painting.body(of: $0, ink[$0.id] ?? []) }
        var moments = (0 ..< Metrics.samples).map { step -> Moment in
            let figures = reel.frame(at: reel.length * Double(step) / Double(Metrics.samples)).figures
            let lines = figures.filter { reel.movers.contains($0.id) && !$0.isGrid && $0.presence > 0.2 }.flatMap(painting.marks)
            return Moment(figures: Dictionary(uniqueKeysWithValues: figures.map { ($0.id, $0) }), ink: fixed.adding(lines), names: resting + sheet.axisNumbers.map(\.bounds))
        }
        for tag in moving {
            guard let seat = still[tag.id], let size = tag.words?.size else { continue }
            let way = Self.way(of: tag, seat, size, moments, bodies, painting)
            ways[tag.id] = way.0
            for (index, frame) in way.frames.enumerated() where way.0.strengths[index] > 0.5 { moments[index].names += frame.map { [$0] } ?? [] }
        }
    }

    /// The seat that is worst at its worst moment the least. The one of the finished picture is kept if it is good enough.
    private static func way(
        of tag: NameTag, _ seat: NamePlan.Seat, _ size: CGSize, _ moments: [Moment], _ bodies: [CGRect], _ painting: Painting
    ) -> (Way, frames: [CGRect?]) {
        let names = moments.map { moment -> NamePlan.Name? in
            guard let figure = moment.figures[tag.figure], let shape = tag.shape(of: figure) else { return nil }
            return NamePlan.Name(id: tag.id, kind: tag.kind, size: size, spots: painting.spots(shape), places: painting.places(shape), area: painting.brush(of: figure).room.area)
        }
        func frames(_ seat: NamePlan.Seat) -> [CGRect?] { names.map { $0.flatMap { $0.frame(at: seat) } } }
        func costs(_ frames: [CGRect?]) -> [CGFloat] {
            zip(frames, moments).map { frame, moment in
                guard let frame else { return 0 }
                let isOutside = !painting.brush.room.page.area.insetBy(dx: -6, dy: -6).contains(frame)
                return NamePlan.conflict(frame, moment.names, moment.ink, bodies) + (isOutside ? Metrics.most * 2 : 0)
            }
        }
        let known = frames(seat), own = costs(known)
        var best = (seat: seat, frames: known, costs: own, worth: worth(own))
        if own.contains(where: { $0 > Metrics.fine }), let first = names.lazy.compactMap({ $0 }).first {
            for option in NamePlan.allOptions(for: first).prefix(first.places.count + 1 + first.spots.count * 8) where option.seat != seat {
                let frames = frames(option.seat), costs = costs(frames)
                let worth = worth(costs)
                if worth < best.worth * 0.8 { best = (option.seat, frames, costs, worth) }
            }
        }
        return (Way(seat: best.seat, strengths: best.costs.map { $0 > Metrics.most ? 0 : 1 }), best.frames)
    }

    private static func worth(_ costs: [CGFloat]) -> CGFloat { (costs.max() ?? 0) + costs.reduce(0, +) / CGFloat(max(costs.count, 1)) * 2 }

    /// The places of a name at one moment, and how much of it is at each. `arrived` runs from 0 to 1 at the very end, when it goes to the place that the
    /// finished picture has for it.
    func seats(of id: String, at time: Double, arrived: Double) -> [(seat: NamePlan.Seat, strength: Double)] {
        guard let seat = still[id] else { return [] }
        guard let way = ways[id] else { return [(seat, 1)] }
        let place = max(0, min(Double(Metrics.samples), time / max(length, 1e-9) * Double(Metrics.samples)))
        let index = min(Int(place), Metrics.samples - 1), next = index + 1 < Metrics.samples ? way.strengths[index + 1] : 1
        let strength = way.strengths[index] + (next - way.strengths[index]) * (place - Double(index))
        return way.seat == seat ? [(seat, max(strength, arrived))] : [(way.seat, strength * (1 - arrived)), (seat, arrived)]
    }
}

private extension NamePlan.Name {
    func frame(at seat: NamePlan.Seat) -> CGRect? {
        let (point, way): (CGPoint?, CGVector)
        switch seat {
        case let .at(place): (point, way) = (places.indices.contains(place) ? places[place] : nil, .zero)
        case let .beside(spot, side): (point, way) = (spots.indices.contains(spot) ? spots[spot] : nil, side)
        case .row, .noted: return nil
        }
        return point.flatMap { $0.isFinite ? NamePlan.frame($0, way, size) : nil }
    }
}
