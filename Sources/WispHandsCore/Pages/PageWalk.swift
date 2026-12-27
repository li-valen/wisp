/// Reads the tree of a page in its order, until the time is over. Nobody is asked for places: they cost WebKit twice the time, and Chromium
/// has none for what is not in view.
struct PageWalk {
    /// Below these there is nothing that they do not say themselves.
    private static let leaves: Set = [
        "AXStaticText", "AXListMarker", "AXColumn", "AXTextField", "AXTextArea", "AXComboBox", "AXPopUpButton", "AXCheckBox", "AXRadioButton",
    ]
    private static let named: Set = ["AXLink", "AXButton"]
    /// No page that somebody reads is nested this deeply, and a thread has little room for functions that call themselves.
    private static let deepest = 100
    /// Each call to a browser that hangs takes `HandsTiming.accessCall`.
    private static let mostUnanswered = 3

    private let isOver: () -> Bool
    private var unanswered = 0
    /// Whether some of the page is missing.
    private(set) var isCut = false

    init(isOver: @escaping () -> Bool) { self.isOver = isOver }

    /// Throws only if the page itself cannot be read, or nothing may be read at all.
    mutating func read(_ page: some PageElement) throws -> PageNode { try node(page, try page.facts(), depth: 0) }

    private mutating func node<Element: PageElement>(_ element: Element, _ facts: PageFacts<Element>, depth: Int) throws -> PageNode {
        var node = facts.node
        // Only dots, but they would say how long it is.
        node.text = ElementKind.isPassword(role: node.role, subrole: node.kind) ? "" : PageSigns.visible(node.text)
        node.name = PageSigns.visible(node.name)
        // The name of a link or button is all its text, unless it holds several things.
        let saysAll = Self.named.contains(node.role) && !node.name.isEmpty && facts.children.count < 2
        guard !Self.leaves.contains(node.role), !saysAll else { return node }
        let rows = node.role == "AXTable" ? try answered { try element.rows() } ?? [] : []
        for child in rows.isEmpty ? facts.children : rows {
            guard !isOver(), depth < Self.deepest, unanswered < Self.mostUnanswered else {
                isCut = true
                break
            }
            guard let next = try answered({ try child.facts() }) else { continue }
            node.children.append(try self.node(child, next, depth: depth + 1))
        }
        return try rows.isEmpty ? node : placed(node, rows)
    }

    /// Chromium counts the cells of each row from 0, also where one from a row above reaches into it: "Pro" would then stand under "Region"
    /// and its price under "Plan". So such rows go by where their cells are, compared with the longest row.
    private mutating func placed(_ table: PageNode, _ rows: [some PageElement]) throws -> PageNode {
        let most = table.children.map(\.children.count).max() ?? 0
        // Something was left out, so it is not known which row is which.
        guard table.children.count == rows.count else { return table }
        var next = table, columns: [Double?] = []
        for (index, row) in table.children.enumerated() {
            guard row.children.count < most, row.children.map(\.column) == Array(row.children.indices) else { continue }
            guard !isOver() else {
                isCut = true
                break
            }
            if columns.isEmpty, let longest = table.children.firstIndex(where: { $0.children.count == most }) { columns = try lefts(in: rows[longest]) }
            let cells = try lefts(in: rows[index])
            guard cells.count == row.children.count else { continue }
            for (cell, left) in cells.enumerated() { next.children[index].children[cell].column = Self.column(at: left, in: columns) ?? -1 }
        }
        return next
    }

    /// The cells of a column begin at the very same place.
    private static func column(at left: Double?, in columns: [Double?]) -> Int? {
        let near = 2.0
        guard let left else { return nil }
        return columns.firstIndex { $0.map { abs($0 - left) <= near } ?? false }
    }

    private mutating func lefts(in row: some PageElement) throws -> [Double?] {
        try (answered { try row.facts().children } ?? []).map { cell in try answered { try cell.left() } ?? nil }
    }

    /// Nil for what has gone meanwhile, as pages change while they are read, or does not answer.
    private mutating func answered<Value>(_ ask: () throws -> Value) throws -> Value? {
        do { return try ask() } catch AccessError.notAllowed { throw AccessError.notAllowed } catch AccessError.busy {
            unanswered += 1
            isCut = true
        } catch is AccessError {}
        return nil
    }
}
