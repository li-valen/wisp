// The order of the walk and what it skips follow Freefall's LiveSupport.swift (MIT, see THIRD_PARTY.md).
import CoreGraphics

/// A control as it was found, before it has a number.
struct FoundElement<Node: AccessNode> {
    let node: Node
    let facts: ElementFacts
    /// The part that can be seen.
    let frame: CGRect
    let isOnTop: Bool
    let isInPage: Bool
    /// Whether something around it can scroll.
    let scrolls: Bool
}

/// Goes through a window and what is open on top of it, from the top down, and keeps the controls that can be seen.
struct ElementWalk<Node: AccessNode> {
    private(set) var found: [FoundElement<Node>] = []
    /// Whether something was left out, for want of time or because the app did not answer.
    private(set) var isCut: Bool
    /// Whether there is a page whose content is not there yet. Browsers build it when they are asked for the first time.
    private(set) var hasEmptyPage = false

    private let looks: NodeLooks<Node>
    private let screens: [CGRect]
    private let controls: @Sendable (Node) throws -> [Node]
    private var places: [Node: Int] = [:]

    /// `controls` names the controls of a web page that can be seen, in one trip. It may leave some out.
    init(
        looks: NodeLooks<Node>, screens: [CGRect] = [], isCut: Bool = false,
        controls: @escaping @Sendable (Node) throws -> [Node] = { _ in [] }
    ) {
        self.looks = looks
        self.screens = screens
        self.isCut = isCut
        self.controls = controls
    }

    /// What surrounds a node.
    private struct Place {
        var clip: CGRect?
        var isOnTop = false
        var isInPage = false
        var scrolls = false
        /// The name of the row around it.
        var row: String?
    }

    private typealias Stop = (node: Node, place: Place)

    /// Reads `onTop` first, so that running out of time never costs what the user is looking at.
    mutating func run(onTop: [Node], window: Node?) throws {
        var stack: [Stop] = (onTop + [window].compactMap { $0 }).reversed().map { ($0, Place()) }
        var isDone = Set<Node>()
        while let stop = stack.popLast() {
            // The same menu can be found on two ways.
            guard isDone.insert(stop.node).inserted else { continue }
            do {
                let inside = try visit(stop)
                stack.append(contentsOf: try (stop.node == window ? onTopFirst(inside) : inside).reversed())
            } catch is NodeLooks<Node>.Spent {
                isCut = true
                return
            } catch let error as AccessError {
                try pass(over: error)
            }
        }
    }

    private mutating func pass(over error: AccessError) throws {
        switch error {
        case .gone: return  // screens change while they are read
        case .notAllowed: throw error
        case .busy, .unsupported, .other: isCut = true
        }
    }

    private func onTopFirst(_ stops: [Stop]) throws -> [Stop] {
        let isOnTop = try stops.map { stop -> Bool in
            do { return try looks.outline(of: stop.node).isOnTop } catch is AccessError { return false }  // met again when visited
        }
        let sorted = zip(stops, isOnTop)
        return sorted.filter(\.1).map(\.0) + sorted.filter { !$0.1 }.map(\.0)
    }

    /// Keeps the node if it is a control, and returns what to visit inside it.
    private mutating func visit(_ stop: Stop) throws -> [Stop] {
        let outline = try looks.outline(of: stop.node)
        // Native menus and sheets lie on top of the window and may be larger. Closed menus have no frame.
        let floats = outline.isOnTop && !stop.place.isInPage
        var inside = stop.place
        if floats {
            guard let frame = outline.solidFrame else { return [] }
            inside.clip = frame
        } else if let frame = outline.solidFrame {
            guard let part = ScreenPart.of(frame, in: stop.place.clip) else { return [] }
            if outline.cutsOffChildren { inside.clip = part }
        }
        inside.isOnTop = stop.place.isOnTop || outline.isOnTop
        inside.isInPage = stop.place.isInPage || outline.isPage
        inside.scrolls = stop.place.scrolls || outline.scrolls
        if let kind = Self.listedKind(outline, in: stop.place) {
            let facts = try keep(stop.node, outline, kind, stop.place)
            if kind == .row { inside.row = facts?.name }
            guard Self.holdsMore(kind, in: stop.place) else { return [] }
        }
        guard !Self.leaves.contains(outline.role) else { return [] }
        if outline.isPage { try search(stop.node, outline, inside) }
        return outline.children.map { ($0, inside) }
    }

    /// Takes the controls the browser names itself. In a long page the walk alone would run out of time before it gets to
    /// the part that can be seen.
    private mutating func search(_ page: Node, _ outline: NodeOutline<Node>, _ place: Place) throws {
        if outline.children.isEmpty { hasEmptyPage = true }
        let named: [Node]
        do { named = try controls(page) } catch let error as AccessError {
            if error == .notAllowed { throw error }
            return  // the walk goes through the page in any case
        }
        for node in named {
            do {
                let outline = try looks.outline(of: node)
                guard let kind = Self.listedKind(outline, in: place) else { continue }
                _ = try keep(node, outline, kind, place)
            } catch let error as AccessError {
                try pass(over: error)
            }
        }
    }

    @discardableResult
    private mutating func keep(
        _ node: Node, _ outline: NodeOutline<Node>, _ kind: ElementKind, _ place: Place
    ) throws -> ElementFacts? {
        guard let whole = outline.solidFrame, let part = ScreenPart.of(whole, in: place.clip),
              let frame = ScreenPart.of(part, on: screens) else { return nil }
        let facts = try looks.facts(of: node, kind: kind)
        guard !(facts.name.isEmpty && Self.needsName(kind)), !Self.isRowText(facts, in: place) else { return facts }
        let element = FoundElement(
            node: node, facts: facts, frame: frame, isOnTop: place.isOnTop, isInPage: place.isInPage, scrolls: place.scrolls
        )
        if let index = places[node] {
            // Met before in the search, which does not say what is around it.
            found[index] = element
        } else {
            places[node] = found.count
            found.append(element)
        }
        return facts
    }

    // MARK: - What is worth listing

    /// Nothing to act on inside, and often many of them.
    private static var leaves: Set<String> {
        ["AXStaticText", "AXImage", "AXScrollBar", "AXSplitter", "AXRuler", "AXColumn", "AXValueIndicator"]
    }

    private static func listedKind(_ outline: NodeOutline<Node>, in place: Place) -> ElementKind? {
        let windowButtons = ["AXCloseButton", "AXMinimizeButton", "AXZoomButton", "AXFullScreenButton"]
        guard let kind = outline.kind, !windowButtons.contains(outline.subrole) else { return nil }
        switch kind {
        case .row: return place.isInPage ? nil : kind  // in a page mostly plain tables
        case .cell: return place.isInPage || place.row != nil ? nil : kind
        default: return kind
        }
    }

    /// Whether to look for more controls inside it.
    private static func holdsMore(_ kind: ElementKind, in place: Place) -> Bool {
        switch kind {
        case .row, .cell, .item, .popup: return true
        case .button: return !place.isInPage  // a popover hangs from the button that opened it
        default: return false
        }
    }

    private static func needsName(_ kind: ElementKind) -> Bool {
        [.row, .cell, .link, .item].contains(kind)
    }

    /// A field that only shows the name of its row, as in the Finder.
    private static func isRowText(_ facts: ElementFacts, in place: Place) -> Bool {
        guard facts.kind == .field, !facts.states.contains(.focused), let row = place.row,
              let value = facts.value else { return false }
        return row.contains(value)
    }
}

extension ElementWalk {
    /// The order they are listed in: what lies on top first, then in rows of 8 points, left to right.
    /// If there are too many, links, rows and cells go first, and fields last.
    static func listed(_ found: [FoundElement<Node>], limit: Int = ListLimits.elements) -> [FoundElement<Node>] {
        let ordered = found.sorted { key($0) < key($1) }
        guard ordered.count > limit else { return ordered }
        let weights = ordered.map {
            ElementKind.weight($0.facts.kind, isFocused: $0.facts.states.contains(.focused), isOnTop: $0.isOnTop)
        }
        let kept = ordered.indices.sorted { (weights[$0], $0) < (weights[$1], $1) }.prefix(limit)
        return kept.sorted().map { ordered[$0] }
    }

    private static func key(_ element: FoundElement<Node>) -> (Int, Double, Double) {
        (element.isOnTop ? 0 : 1, (element.frame.midY / 8).rounded(.down), element.frame.minX)
    }
}
