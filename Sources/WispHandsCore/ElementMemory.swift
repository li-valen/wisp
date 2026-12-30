/// Which number belongs to which element, for one task.
struct ElementMemory<Node: AccessNode> {
    /// An element as Claude last saw it in the list.
    struct Listed {
        let node: Node
        let kind: ElementKind
        let name: String
        /// Whether the name says what it is for, and not what it holds.
        let isNameFixed: Bool
        /// The nearest text beside it, if another one in the list has the same kind and name. Apps use the "Delete" of one row
        /// for the next row once the first is gone.
        var beside: String?
        /// Whose it is. It can be pressed while another app is in front.
        let app: FrontApp
    }

    private(set) var listed: [ElementID: Listed] = [:]
    /// Those with a namesake whose text beside them there was no time to read.
    private(set) var unread: [ElementID] = []
    /// Fields for personal details in `personalApp`, also those that were scrolled away since. The last seen come last.
    private(set) var personal: [Node] = []
    private(set) var personalApp = ""
    /// Whether the last list had a web page in it.
    private(set) var hasPage = false
    /// The windows as they were when Claude's last picture was taken. Nil if the listed one was not in front: then they are not about it.
    var windows: WindowOwners?
    /// The window that was listed, with its number. Once it is on another desktop, nobody else can say where it is.
    var window: (node: Node, number: Int)?
    private var ids: [Node: ElementID] = [:]
    private var highest = 0

    /// Gives the element its number, the old one if it has been listed before.
    mutating func number(_ element: FoundElement<Node>, beside: String?, in app: FrontApp) -> ScreenElement {
        let id = ids[element.node] ?? newNumber()
        let facts = element.facts
        ids[element.node] = id
        listed[id] = Listed(
            node: element.node, kind: facts.kind, name: facts.name, isNameFixed: facts.isNameFixed, beside: beside, app: app
        )
        return ScreenElement(
            id: id, kind: facts.kind, name: facts.name, value: facts.value, states: facts.states, frame: element.frame,
            isOnTop: element.isOnTop, isFixed: !element.scrolls && !element.isOnTop
        )
    }

    private mutating func newNumber() -> ElementID {
        highest += 1
        return ElementID(highest)
    }

    /// For one that Claude has only named, and not seen. If the app has used an element of the list again for it, it gets a number of its own: the old one still
    /// stands for what Claude saw, and that is gone.
    mutating func number(named element: FoundElement<Node>, in app: FrontApp) -> ElementID {
        if let id = ids[element.node], let known = listed[id], known.kind == element.facts.kind, known.name == element.facts.name, known.beside == nil { return id }
        ids[element.node] = nil
        return number(element, beside: nil, in: app).id
    }

    mutating func missing(_ nodes: [Node]) { unread = nodes.compactMap { ids[$0] } }

    mutating func note(beside text: String, of id: ElementID) { listed[id]?.beside = text }

    /// Nobody looks for its text any more.
    mutating func hasRead(_ id: ElementID) { unread.removeAll { $0 == id } }

    /// Says whether one of them is filled in.
    mutating func notePersonalFields(in found: [FoundElement<Node>], app: String) -> Bool {
        // The address bar of a browser is a filled-in field called "address", so with a page only the page counts.
        hasPage = found.contains(where: \.isInPage)
        let seen = found.filter {
            $0.facts.kind.isText && $0.facts.kind != .search && (!hasPage || $0.isInPage)
                && PersonalField.isAsked(by: $0.facts.name, isInPage: $0.isInPage)
        }
        note(personal: seen.map(\.node), app: app)
        return seen.contains { $0.facts.value != nil }
    }

    mutating func note(personal seen: [Node], app: String) {
        let earlier = app == personalApp ? personal.filter { !seen.contains($0) } : []
        personal = (earlier + seen).suffix(20)
        personalApp = app
    }
}
