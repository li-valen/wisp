/// Arithmetic with areas, for `PictureDiff` and `ChangeLog`.
enum ChangeAreas {
    /// The same area in fewer rectangles, the largest first. Rectangles inside another are left out. If there are still more
    /// than `limit`, the two that take in the least besides themselves are joined, again and again.
    static func joined(_ areas: [PixelRect], to limit: Int = WatchLimits.areas) -> [PixelRect] {
        var left = areas.sorted { $0.area > $1.area }.reduce(into: [PixelRect]()) { kept, area in
            if !kept.contains(where: { $0.contains(area) }) { kept.append(area) }
        }
        while left.count > limit, let (one, other) = closest(in: left) {
            let box = one.union(other)
            left = left.filter { !box.contains($0) } + [box]
        }
        return left.sorted { $0.area > $1.area }
    }

    /// One box around each group of areas with fewer than `gap` pixels between them.
    static func grouped(_ areas: [PixelRect], gap: Int) -> [PixelRect] {
        areas.reduce([]) { groups, area in
            var (box, apart) = (area, groups)
            while true {
                let reach = box.padded(by: gap)
                let near = apart.filter { $0.intersection(reach) != nil }
                if near.isEmpty { return apart + [box] }
                // A larger box may reach others.
                box = near.reduce(box) { $0.union($1) }
                apart = apart.filter { $0.intersection(reach) == nil }
            }
        }
    }

    /// The pair whose common box holds the least that is in neither of them.
    private static func closest(in areas: [PixelRect]) -> (PixelRect, PixelRect)? {
        var best: (pair: (PixelRect, PixelRect), waste: Int)?
        for (index, one) in areas.enumerated() {
            for other in areas[(index + 1)...] {
                let shared = one.intersection(other)?.area ?? 0
                let waste = one.union(other).area - one.area - other.area + shared
                if waste < best?.waste ?? .max { best = ((one, other), waste) }
            }
        }
        return best?.pair
    }
}
