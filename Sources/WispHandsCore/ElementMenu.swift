import CoreGraphics

extension ElementReader {
    /// The place is the title in the menu bar, and the name the full title of the item: Claude may have shortened
    /// "Delete Immediately…" to "Delete", and `RiskJudge` has to see all of it. An item that is not there is no error here:
    /// that comes when it is to be pressed.
    func atMenu(_ path: [String]) throws -> Aim {
        let looks = looksForAim(nodes: AimLimits.menuNodes)
        var name = path.last ?? ""
        var place: CGRect?
        var parent = try desktop.menuBar()
        for (level, title) in path.enumerated() {
            guard let holder = parent, let found = try item(title, in: holder, looks) else { break }
            if level == 0 { place = try looks.outline(of: found.node).solidFrame }
            if level == path.count - 1 { name = found.title }
            parent = found.node
        }
        return Aim(
            point: place.map { CGPoint(x: $0.midX, y: $0.midY) }, label: Self.label(name),
            context: ActionContext(app: try desktop.frontApp(), kind: .item, name: name)
        )
    }

    private func item(_ title: String, in holder: Node, _ looks: NodeLooks<Node>) throws -> (node: Node, title: String)? {
        var items = try looks.outline(of: holder).children
        // A title in the menu bar holds its menu, and that the items.
        if items.count == 1, let menu = items.first, try looks.outline(of: menu).role == "AXMenu" {
            items = try looks.outline(of: menu).children
        }
        let titles = try items.map { try looks.details(of: $0).name }
        return Self.index(of: title, in: titles).map { (items[$0], titles[$0]) }
    }

    /// The same title in any case and with or without "…", else the only one that begins like this. Has to agree with how the
    /// item is found when it is pressed.
    private static func index(of title: String, in titles: [String]) -> Int? {
        func plain(_ text: String) -> String {
            let line = text.lowercased().split(whereSeparator: \.isWhitespace).joined(separator: " ")
            let dots = ["…", "..."].first(where: line.hasSuffix)?.count ?? 0
            return line.dropLast(dots).split(separator: " ").joined(separator: " ")
        }
        let wanted = plain(title)
        guard !wanted.isEmpty else { return nil }
        let plainTitles = titles.map(plain)
        if let same = plainTitles.firstIndex(of: wanted) { return same }
        let beginnings = plainTitles.indices.filter { plainTitles[$0].hasPrefix(wanted) }
        return beginnings.count == 1 ? beginnings[0] : nil
    }
}
