import CoreGraphics

/// Makes room for the frames of groups: members inside, everyone else outside, frames apart.
struct GroupRoom {
    static let padding: CGFloat = 12
    /// Where lines come in. An arrowhead of 11 points then stands inside the frame, clear of its border.
    static let entryPadding: CGFloat = 22
    static let margin: CGFloat = 14
    static let titleGap: CGFloat = 6

    /// The sides of a frame across the flow.
    struct Span {
        let low: CGFloat
        let high: CGFloat
    }

    private struct Rule {
        let from: Int
        let to: Int
        let distance: CGFloat
    }

    let graph: LayerGraph
    let order: [[Int]]
    let places: [CGFloat]

    /// Items and the sides of the frames are kept apart by rules of the form "b is at least d after a". Pushing
    /// everything forward solves them, and so does pushing everything back; the mean of both solves them too, and
    /// moves things evenly to both sides.
    func solved() -> (places: [CGFloat], spans: [Span]) {
        let itemCount = graph.items.count
        let wanted = graph.part.groups.indices.map(tightSpan)
        let goals = places + wanted.flatMap { [$0.low, $0.high] }
        let rules = rules(itemCount: itemCount)
        let sorted = Self.sorted(count: goals.count, rules: rules)
        var ahead = goals
        for node in sorted.order {
            for rule in sorted.outgoing[node] { ahead[rule.to] = max(ahead[rule.to], ahead[node] + rule.distance) }
        }
        var back = goals
        for node in sorted.order.reversed() {
            for rule in sorted.outgoing[node] { back[node] = min(back[node], back[rule.to] - rule.distance) }
        }
        let settled = zip(ahead, back).map { ($0 + $1) / 2 }
        let room = GroupRoom(graph: graph, order: order, places: Array(settled.prefix(itemCount)))
        let spans = graph.part.groups.indices.map { group in
            room.span(of: group, within: Span(low: settled[itemCount + group * 2], high: settled[itemCount + group * 2 + 1]))
        }
        return (room.places, spans)
    }

    /// Room along the flow from the border of a frame to its members, on the side where the flow comes in and where it goes out.
    /// A title above the members is room enough for an arrowhead.
    static func roomAlong(_ axis: FlowAxis, titleHeight: CGFloat) -> (before: CGFloat, after: CGFloat) {
        axis == .right ? (entryPadding, entryPadding) : (max(entryPadding, padding + titleHeight), padding)
    }

    /// Room above the members for the title when the flow runs right. When it runs down, the title is in the flow's way.
    private func titleRoom(_ group: Int) -> CGFloat {
        guard graph.axis == .right, let title = graph.part.groups[group].title else { return 0 }
        return title.size.height + Self.titleGap
    }

    /// Room after the members. A line that runs back from outside comes in there, with its arrowhead.
    private func roomAfter(_ group: Int) -> CGFloat {
        let isEntered = graph.part.links.indices.contains { link in
            let ends = graph.part.links[link]
            return graph.isReversed[link] && graph.chains[link].count > 2 && ends.isDrawn
                && graph.part.groupOf[ends.to] == group && graph.part.groupOf[ends.from] != group
        }
        return isEntered ? Self.entryPadding : Self.padding
    }

    private func leastBreadth(_ group: Int) -> CGFloat {
        guard graph.axis == .down, let title = graph.part.groups[group].title else { return 0 }
        return title.size.width + Self.padding * 2
    }

    private func tightSpan(_ group: Int) -> Span {
        let members = graph.items.indices.filter { graph.items[$0].group == group && graph.items[$0].role != .spacer }
        let low = members.map { places[$0] - graph.items[$0].before }.min() ?? 0
        let high = members.map { places[$0] + graph.items[$0].after }.max() ?? 0
        return Span(low: low - Self.padding - titleRoom(group), high: high + roomAfter(group))
    }

    /// The tight span, widened for the title inside the room that was kept for it.
    private func span(of group: Int, within room: Span) -> Span {
        let tight = tightSpan(group)
        let high = max(tight.high, min(room.high, tight.low + leastBreadth(group)))
        return Span(low: min(tight.low, max(room.low, high - leastBreadth(group))), high: high)
    }

    private func rules(itemCount: Int) -> [Rule] {
        func low(_ group: Int) -> Int { itemCount + group * 2 }
        func high(_ group: Int) -> Int { itemCount + group * 2 + 1 }
        let widths = graph.part.groups.indices.map { Rule(from: low($0), to: high($0), distance: leastBreadth($0)) }
        let members = graph.items.indices.flatMap { item -> [Rule] in
            guard let group = graph.items[item].group else { return [] }
            return [
                Rule(from: low(group), to: item, distance: Self.padding + titleRoom(group) + graph.items[item].before),
                Rule(from: item, to: high(group), distance: roomAfter(group) + graph.items[item].after),
            ]
        }
        let neighbors = order.flatMap { layer in
            zip(layer, layer.dropFirst()).map { a, b -> Rule in
                let (first, second) = (graph.items[a], graph.items[b])
                guard first.group != second.group else { return Rule(from: a, to: b, distance: graph.separation(a, b)) }
                return Rule(
                    from: first.group.map(high) ?? a, to: second.group.map(low) ?? b,
                    distance: Self.margin + (first.group == nil ? first.after : 0) + (second.group == nil ? second.before : 0)
                )
            }
        }
        return widths + members + neighbors
    }

    /// An order in which every rule points ahead. Groups keep one order in all layers, so there is always one.
    private static func sorted(count: Int, rules: [Rule]) -> (order: [Int], outgoing: [[Rule]]) {
        var waiting = [Int](repeating: 0, count: count)
        var outgoing = [[Rule]](repeating: [], count: count)
        for rule in rules {
            waiting[rule.to] += 1
            outgoing[rule.from].append(rule)
        }
        var ready = (0 ..< count).filter { waiting[$0] == 0 }
        var next = 0
        while next < ready.count {
            for rule in outgoing[ready[next]] {
                waiting[rule.to] -= 1
                if waiting[rule.to] == 0 { ready.append(rule.to) }
            }
            next += 1
        }
        return (ready, outgoing)
    }
}

extension FlowGroup {
    /// The frame with its title at the top, wherever no line runs through it.
    func placed(in frame: CGRect, axis: FlowAxis, lines: [[CGPoint]]) -> LaidOutBoard.Group {
        let inset = axis == .right ? GroupRoom.entryPadding : GroupRoom.padding
        let title = title.map { title in
            BoardLayout.groupTitle(title, in: CGRect(
                x: frame.minX + inset, y: frame.minY + GroupRoom.padding * 0.75, width: frame.width - inset - GroupRoom.padding, height: title.size.height
            ), lines: lines)
        }
        return LaidOutBoard.Group(id: id, title: title, frame: frame)
    }
}

extension BoardLayout {
    /// The first free stretch of the strip that holds the title, or the longest one, clear of every line.
    static func groupTitle(_ title: SizedLabel, in strip: CGRect, lines: [[CGPoint]]) -> LaidOutBoard.Label {
        let clearance: CGFloat = 4
        let zone = strip.insetBy(dx: 0, dy: -2)
        let blocked = lines.flatMap { line in
            zip(line, line.dropFirst()).compactMap { a, b -> ClosedRange<CGFloat>? in
                guard max(a.y, b.y) >= zone.minY, min(a.y, b.y) <= zone.maxY else { return nil }
                return min(a.x, b.x) - clearance ... max(a.x, b.x) + clearance
            }
        }.sorted { $0.lowerBound < $1.lowerBound }
        var free: [(start: CGFloat, end: CGFloat)] = []
        var start = strip.minX
        for range in blocked {
            if range.lowerBound > start, start < strip.maxX { free.append((start, min(range.lowerBound, strip.maxX))) }
            start = max(start, range.upperBound)
        }
        if start < strip.maxX { free.append((start, strip.maxX)) }
        let longest = free.max { $0.end - $0.start < $1.end - $1.start } ?? (strip.minX, strip.minX)
        let place = free.first { $0.end - $0.start >= title.size.width } ?? longest
        let size = CGSize(width: min(title.size.width, max(place.end - place.start, 0)), height: title.size.height)
        return LaidOutBoard.Label(text: title.text, frame: CGRect(origin: CGPoint(x: place.start, y: strip.minY), size: size))
    }
}
