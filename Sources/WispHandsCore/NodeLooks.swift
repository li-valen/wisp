import CoreGraphics

/// Asks each node only once, and stops when the number of nodes or the time is used up. For one look or one aim, then thrown
/// away. Not for use from two threads.
final class NodeLooks<Node: AccessNode> {
    /// Thrown when nothing more may be asked.
    struct Spent: Error {}

    typealias Clock = @Sendable () -> ContinuousClock.Instant

    private let limit: Int
    private let end: ContinuousClock.Instant?
    private let label: @Sendable (Node) throws -> Node?
    private let now: Clock
    private var outlines: [Node: NodeOutline<Node>] = [:]
    private var read: [Node: NodeDetails] = [:]

    init(
        nodes limit: Int, until end: ContinuousClock.Instant? = nil,
        label: @escaping @Sendable (Node) throws -> Node? = { _ in nil }, now: @escaping Clock = { .now }
    ) {
        self.limit = limit
        self.end = end
        self.label = label
        self.now = now
    }

    func outline(of node: Node) throws -> NodeOutline<Node> {
        if let known = outlines[node] { return known }
        guard outlines.count < limit else { throw Spent() }
        try checkTime()
        let outline = try node.outline()
        outlines[node] = outline
        return outline
    }

    /// The only place that reads the text of a node, so that a password field is never asked for it.
    func details(of node: Node) throws -> NodeDetails {
        if let known = read[node] { return known }
        guard try !outline(of: node).isPassword else { return NodeDetails() }
        try checkTime()
        let details = try node.details()
        read[node] = details
        return details
    }

    /// The text next to the control, or "".
    fileprivate func labelText(of node: Node) throws -> String {
        try checkTime()
        do {
            guard let label = try label(node) else { return "" }
            guard try outline(of: label).role == "AXStaticText" else {
                let own = ElementFacts.oneLine(try details(of: label).name)
                return own.isEmpty ? try textInside(label) : own
            }
            return ElementFacts.oneLine(try text(of: label))
        } catch let error as AccessError where error != .notAllowed {
            return ""  // the control can be used without
        }
    }

    /// What a plain text says.
    func text(of node: Node) throws -> String {
        let details = try details(of: node)
        guard let value = details.value, !value.isEmpty else { return details.name }
        return value
    }

    private func checkTime() throws {
        try Task.checkCancellation()
        if let end, now() >= end { throw Spent() }
    }
}

/// What a control says about itself.
struct ElementFacts: Equatable {
    /// Names and values longer than this are cut. The list cuts them further.
    static let textLimit = 200

    let kind: ElementKind
    let name: String
    let value: String?
    let states: Set<ElementState>

    static func oneLine(_ text: String, limit: Int = textLimit) -> String {
        // A document can be megabytes long, so only its beginning is looked at.
        let words = text.prefix(limit * 4).split(whereSeparator: \.isWhitespace)
        return String(words.joined(separator: " ").prefix(limit))
    }
}

extension NodeLooks {
    func facts(of node: Node, kind: ElementKind) throws -> ElementFacts {
        guard kind != .password else { return ElementFacts(kind: kind, name: "", value: nil, states: []) }
        let details = try details(of: node)
        return ElementFacts(
            kind: kind, name: try name(of: node, kind, own: ElementFacts.oneLine(details.name)),
            value: Self.value(details, kind), states: Self.states(details, kind)
        )
    }

    private func name(of node: Node, _ kind: ElementKind, own: String) throws -> String {
        // What a field calls itself may be no more than an example of what to type, so its label goes first.
        let isLabelFirst = kind.isText
        guard own.isEmpty || isLabelFirst else { return own }
        let label = try Self.hasLabel(kind) ? labelText(of: node) : ""
        guard label.isEmpty else { return label }
        return try own.isEmpty && Self.isNamedByContent(kind) ? textInside(node) : own
    }

    /// The first texts inside, for a row, cell or button without a name of its own. A picture's name only if there is no text.
    /// Leaves out controls, which are listed themselves, except for the field that shows the name in many tables.
    func textInside(_ node: Node) throws -> String {
        var texts: [String] = []
        var pictures: [String] = []
        var queue = ArraySlice(try outline(of: node).children)
        var asked = 0
        while let next = queue.popFirst(), asked < 16, texts.count < 3 {
            asked += 1
            let outline = try outline(of: next)
            switch (outline.role, outline.kind) {
            case ("AXStaticText", _), (_, .field?), (_, .area?):
                texts.append(ElementFacts.oneLine(try text(of: next)))
            case ("AXImage", _):
                pictures.append(ElementFacts.oneLine(try details(of: next).name))
            case (_, nil), (_, .cell?):
                queue.append(contentsOf: outline.children)
            default:
                break
            }
            texts = texts.unique
        }
        let words = texts.isEmpty ? pictures.unique.prefix(1) : texts[...]
        return ElementFacts.oneLine(words.joined(separator: " "))
    }

    private static func isNamedByContent(_ kind: ElementKind) -> Bool {
        switch kind {
        case .button, .link, .tab, .item, .row, .cell, .checkbox, .radio, .switch, .disclosure: return true
        case .field, .search, .area, .password, .combo, .popup, .slider, .stepper: return false
        }
    }

    /// Not rows, links and the like: asking each of them would take too long.
    private static func hasLabel(_ kind: ElementKind) -> Bool {
        kind.isText || [.popup, .checkbox, .radio, .switch, .slider, .stepper].contains(kind)
    }

    private static func value(_ details: NodeDetails, _ kind: ElementKind) -> String? {
        guard kind.isText || [.popup, .slider, .stepper].contains(kind), let value = details.value else { return nil }
        let line = ElementFacts.oneLine(value)
        return line.isEmpty ? nil : line
    }

    private static func states(_ details: NodeDetails, _ kind: ElementKind) -> Set<ElementState> {
        let isOn = details.value == "1"
        var states: Set<ElementState> = []
        switch kind {
        case .checkbox, .switch, .radio, .disclosure: if isOn { states.insert(.on) }
        case .tab: if isOn || details.isSelected { states.insert(.selected) }
        default: if details.isSelected { states.insert(.selected) }
        }
        if details.isFocused { states.insert(.focused) }
        if !details.isEnabled { states.insert(.dimmed) }
        return states
    }
}

private extension [String] {
    /// Without blanks and repeats, in the same order.
    var unique: [String] {
        reduce(into: []) { if !$1.isEmpty, !$0.contains($1) { $0.append($1) } }
    }
}
