import CoreGraphics
import WispCanvas
import WispVisuals

/// The elements of a group in rows: one row for each coset, or for each class when there is no subgroup. What is on top of each other in two rows
/// came from the same element of the subgroup, so the rows are seen to be one row, moved.
struct ElementTable: WrittenDrawing {
    private enum Metrics {
        static let radius: CGFloat = 20
        static let polygonGap: CGFloat = 9
        static let polygonStretch: CGFloat = 1.1
        static let textHeight: CGFloat = 30
        static let textPad: CGFloat = 20
        static let textStretch: CGFloat = 1.5
        static let gap: CGFloat = 6
        static let bandPad: CGFloat = 7
        static let bandGap: CGFloat = 10
        static let nameGap: CGFloat = 14
        static let corner: CGFloat = 9
        static let mostColumns = 3
        /// For the line under a table of classes.
        static let captionHeight: CGFloat = 34
    }

    private struct Row {
        let name: InkWords
        let elements: [Permutation]
        let names: [InkWords]
    }

    /// Where the rows are, from the top left corner of the table. They run down the first column and then down the next.
    private struct Plan {
        let bands: [CGRect]
        let chips: [[CGRect]]
        let nameWidth: CGFloat
        let size: CGSize
        let columns: Int
        /// The most lines that a row takes.
        let lines: Int

        init(_ counts: [Int], chip: CGSize, nameWidth: CGFloat, across: Int, columns: Int) {
            let left = Metrics.bandPad + nameWidth
            let width = left + CGFloat(across) * (chip.width + Metrics.gap) - Metrics.gap + Metrics.bandPad
            let perColumn = (counts.count + columns - 1) / columns
            let bands = counts.enumerated().reduce(into: [CGRect]()) { bands, row in
                let (column, isTop) = (CGFloat(row.offset / perColumn), row.offset.isMultiple(of: perColumn))
                let lines = CGFloat((row.element + across - 1) / across)
                let top = isTop ? 0 : (bands.last?.maxY ?? 0) + Metrics.bandGap
                bands.append(CGRect(x: column * (width + Metrics.bandGap), y: top, width: width, height: lines * (chip.height + Metrics.gap) - Metrics.gap + Metrics.bandPad * 2))
            }
            chips = zip(counts, bands).map { count, band in
                (0 ..< count).map { index in
                    CGRect(origin: CGPoint(
                        x: band.minX + left + CGFloat(index % across) * (chip.width + Metrics.gap), y: band.minY + Metrics.bandPad + CGFloat(index / across) * (chip.height + Metrics.gap)
                    ), size: chip)
                }
            }
            (self.bands, self.nameWidth, self.columns) = (bands, nameWidth, columns)
            size = CGSize(width: bands.map(\.maxX).max() ?? 0, height: bands.map(\.maxY).max() ?? 0)
            lines = ((counts.max() ?? 1) + across - 1) / across
        }
    }

    var size: CGSize { CGSize(width: max(plan.size.width, caption?.size.width ?? 0), height: plan.size.height + (caption == nil ? 0 : Metrics.captionHeight)) }
    private let picture: GroupWord
    private let rows: [Row]
    private let colors: [Permutation: Int]
    private let corners: Int?
    private let plan: Plan
    private let stretch: CGFloat
    /// What the rows are, when they are no cosets.
    private let caption: InkWords?

    init(_ picture: GroupWord, in box: CGSize) {
        self.picture = picture
        let sets = picture.subgroup == nil ? picture.group.classes : picture.cosets.map(\.elements)
        let isMath: Bool
        if case let .dihedral(count) = picture.group.kind { (corners, isMath) = (count, true) } else { (corners, isMath) = (nil, picture.group.hasMathNames) }
        let sizes = sets.map { String($0.count) }.joined(separator: "+")
        caption = picture.subgroup == nil ? InkShelf.words("conjugacy classes: $\(picture.group.elements.count)=\(sizes)$", .label) : nil
        rows = sets.enumerated().map { index, elements in
            let name = picture.subgroup == nil ? String(elements.count) : Self.name(of: picture.cosets[index], number: index, picture)
            return Row(name: InkShelf.words(name, .label), elements: elements, names: elements.map { InkShelf.words(isMath ? "$\(picture.group.name($0))$" : picture.group.name($0), .label) })
        }
        colors = Dictionary(uniqueKeysWithValues: sets.enumerated().flatMap { index, elements in elements.map { ($0, picture.subgroup == nil ? index : picture.color($0)) } })
        (plan, stretch) = Self.plan(rows, isPolygon: corners != nil, in: CGSize(width: box.width, height: box.height - (caption == nil ? 0 : Metrics.captionHeight)))
    }

    private static func name(of coset: GroupWord.Coset, number: Int, _ picture: GroupWord) -> String {
        guard number > 0 else { return "$H$" }
        let leader = picture.group.name(coset.leader).replacingOccurrences(of: " ", with: "\\,")
        return picture.isRight ? "$H" + leader + "$" : "$" + leader + "H$"
    }

    // MARK: - Where everything goes

    /// The arrangement that fits, with as few columns and lines as possible, and then as large as there is room.
    private static func plan(_ rows: [Row], isPolygon: Bool, in box: CGSize) -> (Plan, CGFloat) {
        let counts = rows.map(\.elements.count)
        let nameWidth = (rows.map(\.name.size.width).max() ?? 0) + Metrics.nameGap
        let widest = rows.flatMap(\.names).map(\.size.width).max() ?? 0
        let side = Metrics.radius * 2
        let natural = isPolygon ? CGSize(width: side + Metrics.polygonGap + widest + 18, height: side + 10) : CGSize(width: widest + Metrics.textPad, height: Metrics.textHeight)
        func plan(_ across: Int, _ columns: Int, _ stretch: CGFloat) -> Plan {
            Plan(counts, chip: CGSize(width: natural.width * stretch, height: natural.height * stretch), nameWidth: nameWidth, across: across, columns: columns)
        }
        func fit(_ plan: Plan) -> CGFloat { min(box.width / plan.size.width, box.height / plan.size.height) }
        let most = counts.max() ?? 1
        let options = (1 ... Metrics.mostColumns).flatMap { columns in (1 ... most).map { across -> (across: Int, columns: Int, stretch: CGFloat, worth: CGFloat) in
            let first = plan(across, columns, 1)
            // Only the chips grow, so there is always room for what this gives.
            let (fit, stretch) = (fit(first), max(1, min(isPolygon ? Metrics.polygonStretch : Metrics.textStretch, fit(first))))
            return (across, columns, stretch, (fit < 1 ? fit * 3 - 3 : stretch - 1) - CGFloat(columns) * 0.2 - CGFloat(first.lines) * 0.12)
        } }
        let best = options.max { $0.worth < $1.worth } ?? options[0]
        return (plan(best.across, best.columns, best.stretch), best.stretch)
    }

    // MARK: - Ink

    func marks(around middle: CGPoint, _ figure: Figure, _ brush: Brush) -> [InkMark] {
        let way = CGVector(dx: middle.x - plan.size.width / 2, dy: middle.y - size.height / 2)
        let words = caption.map { [$0.mark(at: CGPoint(x: middle.x, y: middle.y + size.height / 2 - $0.size.height / 2), brush.theme.softInk)] } ?? []
        // What is still on its way comes last, on top of the rows that are there.
        return words + rows.indices.flatMap { band($0, way, figure, brush) } + rows.indices.reversed().flatMap { chips($0, way, figure, brush) }
    }

    private func part(of row: Int, _ reach: Double) -> Double {
        row == 0 ? 1 : Ease.smooth(reach * Double(rows.count - 1) - Double(row - 1))
    }

    private func band(_ row: Int, _ way: CGVector, _ figure: Figure, _ brush: Brush) -> [InkMark] {
        let (box, part) = (plan.bands[row].offsetBy(dx: way.dx, dy: way.dy), part(of: row, figure.reach))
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
            let end = plan.chips[row][index]
            let start = picture.subgroup == nil ? end : plan.chips[0][index]
            let corner = start.origin.mixed(with: end.origin, by: part) + way
            return chip(rows[row].elements[index], rows[row].names[index], CGRect(origin: corner, size: end.size), "\(figure.id) \(row) \(index)", brush)
                .map { $0.faded(Ease.ramp(part, 0, 0.3)) }
        }
    }

    private func chip(_ element: Permutation, _ name: InkWords, _ box: CGRect, _ seed: String, _ brush: Brush) -> [InkMark] {
        let marker = Hue.number(colors[element] ?? 0, brush.theme)
        let under = InkMark.fill(CGPath(roundedRect: box, cornerWidth: Metrics.corner, cornerHeight: Metrics.corner, transform: nil), brush.theme.card.mixed(with: marker.tint, by: 0.62))
        guard let corners else { return [under, name.mark(at: CGPoint(x: box.midX, y: box.midY), brush.theme.ink)] }
        // A square is smaller than the circle through its corners.
        let radius = Metrics.radius * stretch * (corners == 4 ? 1.12 : 0.96)
        let look = PolygonPose.Look(fill: brush.theme.card, weight: 1.8, dot: 4 * stretch, showsAxis: false, seed: seed)
        let left = box.minX + 7 + Metrics.radius * stretch
        let middle = (left + Metrics.radius * stretch + box.maxX) / 2
        return [under] + PolygonPose(element, count: corners).marks(around: CGPoint(x: left, y: box.midY), radius: radius, at: 1, look, brush)
            + [name.mark(at: CGPoint(x: middle, y: box.midY), brush.theme.ink)]
    }
}
