import CoreGraphics
import WispCanvas

/// Where names stand while their things move. Two names that keep clear of each other in the finished picture can meet on the way, and a curve can run
/// through its own name. So the whole way is looked at first. A name stays on its side as long as that is free, then it is gone for a moment and comes
/// back on another one, and where no side is free it waits.
struct NamePlay: Sendable {
    private enum Metrics {
        static let samples = 14
        /// Standing in the way costs nothing up to the first of these, and above the second one it is better not to see the name.
        static let fine: CGFloat = 60, most: CGFloat = 200
        /// What it costs to change the side, next to being hidden for one of the samples.
        static let change: CGFloat = 260
    }

    private struct Moment {
        let figures: [String: Figure]
        let ink: InkMap
        var names: [CGRect]
    }

    private let still: [String: NamePlan.Seat]
    private let length: Double
    /// The seats of a name at even times over the play. Nil while there is none for it.
    private var ways: [String: [NamePlan.Seat?]] = [:]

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
            ways[tag.id] = way.map(\.seat)
            for (index, step) in way.enumerated() { moments[index].names += step.frame.map { [$0] } ?? [] }
        }
    }

    // MARK: - One name

    private typealias Step = (seat: NamePlan.Seat?, frame: CGRect?)

    /// The cheapest way through all samples that ends on the seat of the finished picture.
    private static func way(
        of tag: NameTag, _ seat: NamePlan.Seat, _ size: CGSize, _ moments: [Moment], _ bodies: [CGRect], _ painting: Painting
    ) -> [Step] {
        let names = moments.map { moment -> NamePlan.Name? in
            guard let figure = moment.figures[tag.figure], let shape = tag.shape(of: figure) else { return nil }
            return NamePlan.Name(id: tag.id, kind: tag.kind, size: size, spots: painting.spots(shape), places: painting.places(shape), area: painting.brush(of: figure).room.area)
        }
        guard let first = names.lazy.compactMap({ $0 }).first else { return moments.map { _ in (nil, nil) } }
        let near = first.places.count + 1 + first.spots.count * 8
        let seats = [seat] + NamePlan.allOptions(for: first).prefix(near).map(\.seat).filter { $0 != seat }
        let frames = seats.map { seat in names.map { $0?.frame(at: seat) } }
        let costs = zip(moments.indices, moments).map { index, moment in
            frames.map { cost(of: $0[index], at: moment, bodies, painting) } + [Metrics.most]
        }
        return cheapest(costs).enumerated().map { index, place in place < seats.count ? (seats[place], frames[place][index]) : (nil, nil) }
    }

    private static func cost(of frame: CGRect?, at moment: Moment, _ bodies: [CGRect], _ painting: Painting) -> CGFloat {
        guard let frame else { return Metrics.most }
        let isOutside = !painting.brush.room.page.area.insetBy(dx: -6, dy: -6).contains(frame)
        return isOutside ? Metrics.most * 4 : max(0, NamePlan.conflict(frame, moment.names, moment.ink, bodies) - Metrics.fine) * 2
    }

    /// For each sample the place with the lowest sum over all of them, changes included. The last column is that of a name that is not there, and place 0 is
    /// where it has to be in the end.
    private static func cheapest(_ costs: [[CGFloat]]) -> [Int] {
        guard let first = costs.first else { return [] }
        let hidden = first.count - 1
        func change(_ from: Int, _ to: Int) -> CGFloat { from == to ? 0 : from == hidden || to == hidden ? Metrics.change / 4 : Metrics.change }
        var (sums, trails) = (first, [[Int]]())
        for column in costs.dropFirst() {
            // From anywhere else one always comes from the cheapest place, or from being hidden.
            let best = sums.indices.min { sums[$0] < sums[$1] } ?? 0
            let from = sums.indices.map { place in [place, best, hidden].min { sums[$0] + change($0, place) < sums[$1] + change($1, place) } ?? place }
            sums = sums.indices.map { sums[from[$0]] + change(from[$0], $0) + column[$0] }
            trails.append(from)
        }
        let last = sums.indices.min { sums[$0] + change($0, 0) < sums[$1] + change($1, 0) } ?? 0
        return trails.reversed().reduce(into: [last]) { way, from in way.append(from[way[way.count - 1]]) }.reversed()
    }

    /// The places of a name at one moment, and how much of it is at each. `arrived` runs from 0 to 1 at the very end, when it goes to the place that the
    /// finished picture has for it.
    func seats(of id: String, at time: Double, arrived: Double) -> [(seat: NamePlan.Seat, strength: Double)] {
        guard let seat = still[id] else { return [] }
        guard let way = ways[id] else { return [(seat, 1)] }
        let place = max(0, min(Double(Metrics.samples), time / max(length, 1e-9) * Double(Metrics.samples)))
        let index = min(Int(place), Metrics.samples - 1), part = place - Double(index)
        let (now, next) = (way[index], index + 1 < way.count ? way[index + 1] : seat)
        // It goes in the first half of the time between two samples and comes back in the second half.
        let own = now == next ? [(now, 1.0)] : [(now, max(0, 1 - part * 2)), (next, max(0, part * 2 - 1))]
        let rest = own.compactMap { item in item.0.map { (seat: $0, strength: $0 == seat ? max(item.1, arrived) : item.1 * (1 - arrived)) } }
        return rest.contains { $0.seat == seat } || arrived == 0 ? rest : rest + [(seat, arrived)]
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
