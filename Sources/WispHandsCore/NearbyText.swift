import CoreGraphics

// Text that is not a control's own name but says what it is about.

extension NodeLooks {
    /// How far up to look for a text beside a control, and how many things to ask on each level.
    private static var levelsToText: Int { 6 }
    private static var thingsBeside: Int { 8 }
    /// What is larger is a part of the page and not a button that was drawn by hand.
    private static var largestButton: CGSize { CGSize(width: 480, height: 90) }

    /// The nearest text beside a control, such as the name of its row. The one before it counts more than the one after it.
    /// "" when there is none close by.
    func textBeside(_ node: Node) throws -> String {
        var inner = node
        for _ in 0..<Self.levelsToText {
            guard let outer = try parent(of: inner) else { return "" }
            let outline = try outline(of: outer)
            guard let index = outline.children.firstIndex(of: inner) else { return "" }
            let nearest = outline.children.indices.filter { $0 != index }.sorted {
                (abs($0 - index), $0) < (abs($1 - index), $1)
            }
            for other in nearest.prefix(Self.thingsBeside) {
                let text = try text(ofNeighbour: outline.children[other])
                if !text.isEmpty { return text }
            }
            if outline.isPage || outline.role == "AXWindow" { return "" }
            inner = outer
        }
        return ""
    }

    /// Not what a field holds: that changes while somebody types.
    private func text(ofNeighbour node: Node) throws -> String {
        do {
            let outline = try outline(of: node)
            switch (outline.role, outline.kind) {
            case ("AXStaticText", _): return ElementFacts.oneLine(try text(of: node))
            case (_, .link?): return try facts(of: node, kind: .link).name
            case (_, nil), (_, .cell?): return try textInside(node, withFields: false)
            default: return ""
            }
        } catch AccessError.gone {
            return ""
        }
    }

    /// What something without a control's role is called: many pages draw a button as a plain box with a text in it. `path`
    /// leads from the thing outwards.
    func plainName(of path: [Node]) throws -> String {
        guard let thing = path.first else { return "" }
        if try outline(of: thing).role == "AXStaticText" {
            let text = ElementFacts.oneLine(try text(of: thing))
            if text.hasLetters { return text }
        } else {
            guard try isButtonSized(thing) else { return "" }
            let own = ElementFacts.oneLine(try details(of: thing).name)
            if own.hasLetters { return own }
            let inside = try textInside(thing, withFields: false)
            if inside.hasLetters { return inside }
        }
        for outer in path.dropFirst() {
            guard try isButtonSized(outer) else { return "" }
            let name = ElementFacts.oneLine(try details(of: outer).name)
            if name.hasLetters { return name }
        }
        return ""
    }

    private func isButtonSized(_ node: Node) throws -> Bool {
        guard let size = try outline(of: node).frame?.size else { return false }
        return size.width <= Self.largestButton.width && size.height <= Self.largestButton.height
    }
}

private extension String {
    /// Icon fonts use signs that are neither letters nor numbers.
    var hasLetters: Bool { contains { $0.isLetter || $0.isNumber } }
}
