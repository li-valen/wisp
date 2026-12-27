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
        // `MacHands` finds the item in the same way, so the one asked about is the one pressed.
        return MenuPath.index(of: title, in: titles).map { (items[$0], titles[$0]) }
    }
}
