import CoreGraphics
import WispCanvas
import WispVisuals

/// The elements of a group in rows: one row for each coset, or for each class when there is no subgroup. What is on top of each other in two rows
/// came from the same element of the subgroup, so the rows are seen to be one row, moved.
struct ElementTable: WrittenDrawing {
    private enum Metrics {
        static let radius: CGFloat = 17
        static let textHeight: CGFloat = 30
        static let textPad: CGFloat = 20
        static let gap: CGFloat = 6
        static let bandPad: CGFloat = 7
        static let bandGap: CGFloat = 10
        static let nameGap: CGFloat = 12
        static let corner: CGFloat = 9
        static let mostStretch: CGFloat = 1.35
    }

    private struct Row {
        let name: InkWords
        let elements: [Permutation]
        let names: [InkWords]
    }

    /// How the rows are put on the paper.
    private struct Plan {
        let chip: CGSize
        let nameWidth: CGFloat
        /// Chips next to each other, and bands next to each other.
        let across: Int, columns: Int
        let lines: Int, rows: Int

        var band: CGSize {
            CGSize(
                width: nameWidth + CGFloat(across) * (chip.width + Metrics.gap) - Metrics.gap + Metrics.bandPad * 2,
                height: CGFloat(lines) * (chip.height + Metrics.gap) - Metrics.gap + Metrics.bandPad * 2
            )
        }

        var size: CGSize {
            CGSize(width: CGFloat(columns) * (band.width + Metrics.bandGap) - Metrics.bandGap, height: CGFloat(rows) * (band.height + Metrics.bandGap) - Metrics.bandGap)
        }

        /// From the top left corner of the table. Rows run down the first column and then down the next.
        func frame(ofBand index: Int) -> CGRect {
            CGRect(origin: CGPoint(x: CGFloat(index / rows) * (band.width + Metrics.bandGap), y: CGFloat(index % rows) * (band.height + Metrics.bandGap)), size: band)
        }

        func frame(ofChip chip: Int, inBand band: Int) -> CGRect {
            let box = frame(ofBand: band)
            return CGRect(origin: CGPoint(
                x: box.minX + Metrics.bandPad + nameWidth + CGFloat(chip % across) * (self.chip.width + Metrics.gap),
                y: box.minY + Metrics.bandPad + CGFloat(chip / across) * (self.chip.height + Metrics.gap)
            ), size: self.chip)
        }
    }

    var size: CGSize { plan.size }
    private let picture: GroupWord
    private let rows: [Row]
    private let colors: [Permutation: Int]
    private let corners: Int?
    private let plan: Plan
    private let stretch: CGFloat

    init(_ picture: GroupWord, in box: CGSize) {
        self.picture = picture
        let sets = picture.subgroup == nil ? picture.group.classes : picture.cosets.map(\.elements)
        let isMath: Bool
        if case let .dihedral(count) = picture.group.kind { (corners, isMath) = (count, true) } else { (corners, isMath) = (nil, false) }
        rows = sets.enumerated().map { index, elements in
            let name = picture.subgroup == nil ? String(elements.count) : Self.name(of: picture.cosets[index], number: index, picture)
            return Row(name: InkShelf.words(name, .label), elements: elements, names: elements.map { InkShelf.words(isMath ? "$\(picture.group.name($0))$" : picture.group.name($0), .label) })
        }
        colors = Dictionary(uniqueKeysWithValues: sets.enumerated().flatMap { index, elements in elements.map { ($0, picture.subgroup == nil ? index : picture.color($0)) } })
        (plan, stretch) = Self.plan(rows, isPolygon: corners != nil, in: box)
    }

    private static func name(of coset: GroupWord.Coset, number: Int, _ picture: GroupWord) -> String {
        guard number > 0 else { return "$H$" }
        let leader = picture.group.name(coset.leader).replacingOccurrences(of: " ", with: "\\,")
        return picture.isRight ? "$H" + leader + "$" : "$" + leader + "H$"
    }

    // MARK: - Where everything goes

    /// The arrangement that fills the room best, with as few columns as possible.
    private static func plan(_ rows: [Row], isPolygon: Bool, in box: CGSize) -> (Plan, CGFloat) {
        let most = rows.map(\.elements.count).max() ?? 1
        let name = (rows.map(\.name.size.width).max() ?? 0) + Metrics.nameGap
        let widest = rows.flatMap(\.names).map(\.size.width).max() ?? 0
        let natural = isPolygon
            ? CGSize(width: max(Metrics.radius * 2 + 24, widest + 14), height: Metrics.radius * 2 + 40) : CGSize(width: widest + Metrics.textPad, height: Metrics.textHeight)
        let options = (1 ... 3).flatMap { columns in (1 ... 4).map { lines in (columns, lines) } }.filter { $0.1 == 1 || most / $0.1 >= 2 }.map { columns, lines -> (Plan, CGFloat) in
            func plan(_ stretch: CGFloat) -> Plan {
                Plan(
                    chip: CGSize(width: natural.width * stretch, height: natural.height * stretch), nameWidth: name, across: (most + lines - 1) / lines, columns: columns,
                    lines: lines, rows: (rows.count + columns - 1) / columns
                )
            }
            let size = plan(1).size
            let fit = min(box.width / size.width, box.height / size.height)
            // Only the chips grow, so there is always room for what this gives.
            let stretch = max(1, min(Metrics.mostStretch, fit))
            return (plan(stretch), min(fit, Metrics.mostStretch) - CGFloat(columns - 1) * 0.12 - CGFloat(lines - 1) * 0.06)
        }
        let best = options.max { $0.1 < $1.1 } ?? options[0]
        return (best.0, best.0.chip.height / natural.height)
    }

    // MARK: - Ink

    func marks(around middle: CGPoint, _ figure: Figure, _ brush: Brush) -> [InkMark] {
        let way = CGVector(dx: middle.x - size.width / 2, dy: middle.y - size.height / 2)
        // What is still on its way comes last, on top of the rows that are there.
        return rows.indices.flatMap { band($0, way, figure, brush) } + rows.indices.reversed().flatMap { chips($0, way, figure, brush) }
    }

    private func part(of row: Int, _ reach: Double) -> Double {
        row == 0 ? 1 : Ease.smooth(reach * Double(rows.count - 1) - Double(row - 1))
    }

    private func band(_ row: Int, _ way: CGVector, _ figure: Figure, _ brush: Brush) -> [InkMark] {
        let (box, part) = (plan.frame(ofBand: row).offsetBy(dx: way.dx, dy: way.dy), part(of: row, figure.reach))
        guard part > 0 else { return [] }
        let name = rows[row].name
        let path = CGPath(roundedRect: box, cornerWidth: Metrics.corner + 4, cornerHeight: Metrics.corner + 4, transform: nil)
        let place = CGPoint(x: box.minX + Metrics.bandPad + (plan.nameWidth - Metrics.nameGap) / 2 + 3, y: box.midY)
        return [.fill(path, brush.theme.card.opacity(0.85)).faded(part), name.mark(at: place, brush.theme.ink).faded(part)]
    }

    /// Each element of a coset comes from the one of the subgroup that it was made of.
    private func chips(_ row: Int, _ way: CGVector, _ figure: Figure, _ brush: Brush) -> [InkMark] {
        let part = part(of: row, figure.reach)
        guard part > 0 else { return [] }
        return rows[row].elements.indices.flatMap { index -> [InkMark] in
            let end = plan.frame(ofChip: index, inBand: row)
            let start = picture.subgroup == nil ? end : plan.frame(ofChip: index, inBand: 0)
            let corner = start.origin.mixed(with: end.origin, by: part) + way
            return chip(rows[row].elements[index], rows[row].names[index], CGRect(origin: corner, size: end.size), "\(figure.id) \(row) \(index)", brush)
                .map { $0.faded(Ease.ramp(part, 0, 0.3)) }
        }
    }

    private func chip(_ element: Permutation, _ name: InkWords, _ box: CGRect, _ seed: String, _ brush: Brush) -> [InkMark] {
        let marker = Hue.number(colors[element] ?? 0, brush.theme)
        let under = InkMark.fill(CGPath(roundedRect: box, cornerWidth: Metrics.corner, cornerHeight: Metrics.corner, transform: nil), brush.theme.card.mixed(with: marker.tint, by: 0.62))
        guard let corners else { return [under, name.mark(at: CGPoint(x: box.midX, y: box.midY), brush.theme.ink)] }
        let radius = Metrics.radius * stretch
        let look = PolygonPose.Look(fill: brush.theme.card, weight: 1.7, dot: 3.6 * stretch, showsAxis: false, seed: seed)
        let place = CGPoint(x: box.midX, y: box.minY + radius + 8 * stretch)
        return [under] + PolygonPose(element, count: corners).marks(around: place, radius: radius, at: 1, look, brush)
            + [name.mark(at: CGPoint(x: box.midX, y: box.maxY - 12 * stretch), brush.theme.ink)]
    }
}
