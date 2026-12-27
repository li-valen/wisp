/// Which number belongs to which element, for one task.
struct ElementMemory<Node: AccessNode> {
    /// An element as Claude last saw it in the list.
    struct Listed {
        let node: Node
        let kind: ElementKind
        let name: String
    }

    private(set) var listed: [ElementID: Listed] = [:]
    /// Fields for personal details in `personalApp`, also those that were scrolled away since. The last seen come last.
    private(set) var personal: [Node] = []
    private(set) var personalApp = ""
    private var ids: [Node: ElementID] = [:]

    /// Gives the element its number, the old one if it has been listed before.
    mutating func number(_ element: FoundElement<Node>) -> ScreenElement {
        let id = ids[element.node] ?? ElementID(ids.count + 1)
        let facts = element.facts
        ids[element.node] = id
        listed[id] = Listed(node: element.node, kind: facts.kind, name: facts.name)
        return ScreenElement(
            id: id, kind: facts.kind, name: facts.name, value: facts.value, states: facts.states, frame: element.frame,
            isOnTop: element.isOnTop
        )
    }

    mutating func notePersonalFields(in found: [FoundElement<Node>], app: String) {
        // The address bar of a browser is a filled-in field called "address", so with a page only the page counts.
        let hasPage = found.contains(where: \.isInPage)
        let seen = found.filter {
            $0.facts.kind.isText && $0.facts.kind != .search && (!hasPage || $0.isInPage)
                && PersonalField.isAsked(by: $0.facts.name, isInPage: $0.isInPage)
        }.map(\.node)
        let earlier = app == personalApp ? personal.filter { !seen.contains($0) } : []
        personal = (earlier + seen).suffix(20)
        personalApp = app
    }
}
