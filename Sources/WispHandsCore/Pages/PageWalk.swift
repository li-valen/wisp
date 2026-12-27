/// Reads the tree of a page in its order, until the time is over. Nobody is asked for places: they cost WebKit twice the time, and Chromium
/// has none for what is not in view.
struct PageWalk {
    /// Below these there is nothing that they do not say themselves.
    private static let leaves: Set = [
        "AXStaticText", "AXListMarker", "AXColumn", "AXTextField", "AXTextArea", "AXComboBox", "AXPopUpButton", "AXCheckBox", "AXRadioButton",
    ]
    private static let named: Set = ["AXLink", "AXButton"]
    /// No page that somebody reads is nested this deeply.
    private static let deepest = 200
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
        let children = node.role == "AXTable" ? try answered { try element.rows() } ?? [] : facts.children
        for child in children.isEmpty ? facts.children : children {
            guard !isOver(), depth < Self.deepest, unanswered < Self.mostUnanswered else {
                isCut = true
                break
            }
            guard let next = try answered({ try child.facts() }) else { continue }
            node.children.append(try self.node(child, next, depth: depth + 1))
        }
        return node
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
