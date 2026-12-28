import CoreGraphics

/// One control on the screen, as the element list names it. Never logged.
public struct ScreenElement: Equatable, Sendable {
    public let id: ElementID
    public let kind: ElementKind
    /// What it is called, or "".
    public let name: String
    /// What it holds. Nil when empty, and always nil for a password field.
    public let value: String?
    public let states: Set<ElementState>
    /// In Quartz global points, already cut to the part that can be seen.
    public let frame: CGRect
    /// Whether an open menu, popover, sheet or dialog holds it.
    public let isOnTop: Bool
    /// Whether it stays where it is when its window is scrolled, like a button in a toolbar. False when nobody knows.
    public let isFixed: Bool

    public init(
        id: ElementID, kind: ElementKind, name: String, value: String? = nil, states: Set<ElementState> = [], frame: CGRect,
        isOnTop: Bool = false, isFixed: Bool = false
    ) {
        self.id = id
        self.kind = kind
        self.name = kind == .password ? "" : name
        self.value = kind == .password ? nil : value
        self.states = states
        self.frame = frame
        self.isOnTop = isOnTop
        self.isFixed = isFixed
    }
}

/// Raw values are the words in the list. "on" also stands for checked and for a chosen radio button.
public enum ElementState: String, CaseIterable, Sendable {
    case focused, selected, on, dimmed
}

/// The kinds of element worth listing. Raw values are the words in the list, so they are short.
public enum ElementKind: String, CaseIterable, Sendable {
    case button, link, field, search, area, password, combo, checkbox, `switch`, radio, tab, popup, item, slider, stepper
    case disclosure, row, cell

    /// The kind for an accessibility role and subrole, or nil for one the list leaves out, such as plain text.
    public init?(role: String, subrole: String) {
        guard let kind = Self.isPassword(role: role, subrole: subrole)
            ? .password : Self.bySubrole[subrole] ?? Self.byRole[role] else { return nil }
        self = kind
    }

    public static func isPassword(role: String, subrole: String) -> Bool {
        role == "AXSecureTextField" || subrole == "AXSecureTextField"
    }

    /// Whether it takes typed text. A password field does not: Wisp never types into one.
    public var isText: Bool {
        switch self {
        case .field, .search, .area, .combo: return true
        default: return false
        }
    }

    /// What is left out first when a list gets too long: the highest numbers. Links and rows are often many, and the fields and
    /// buttons of a form are what a task needs.
    static func weight(_ kind: ElementKind, isFocused: Bool, isOnTop: Bool) -> Int {
        if isOnTop { return 0 }
        if kind.isText || isFocused { return 1 }
        return kind.isOftenMany ? 3 : 2
    }

    var isOftenMany: Bool { [.link, .row, .cell].contains(self) }

    private static let bySubrole: [String: ElementKind] = [
        "AXSearchField": .search, "AXSwitch": .switch, "AXTabButton": .tab,
    ]

    private static let byRole: [String: ElementKind] = [
        "AXButton": .button, "AXLink": .link, "AXTextField": .field, "AXTextArea": .area, "AXComboBox": .combo,
        "AXCheckBox": .checkbox, "AXRadioButton": .radio, "AXPopUpButton": .popup, "AXMenuButton": .popup,
        "AXMenuItem": .item, "AXSlider": .slider, "AXIncrementor": .stepper, "AXDisclosureTriangle": .disclosure,
        "AXRow": .row, "AXCell": .cell,
    ]
}

/// The app in front and its front window.
public struct FrontApp: Equatable, Sendable {
    public let name: String
    public let bundleID: String
    /// The title of the front window, or "".
    public let window: String
    /// Where that window is, in Quartz global points. Nil when the app does not say.
    public let frame: CGRect?

    public init(name: String, bundleID: String, window: String = "", frame: CGRect? = nil) {
        self.name = name
        self.bundleID = bundleID
        self.window = window
        self.frame = frame
    }

    /// Whatever its window is called by now.
    public func isSame(as other: FrontApp) -> Bool {
        bundleID == other.bundleID && name == other.name
    }

    /// Whether it shows the same chat, tab or document as well, as far as the title says. Only its letters count, because many titles
    /// count unread mail or time. A title without any may be the phone number of a chat, and then all of it counts. Without a title on
    /// either side nothing is known, and the app decides.
    func showsSame(as other: FrontApp) -> Bool {
        guard isSame(as: other) else { return false }
        if [window, other.window].contains(where: { $0.allSatisfy(\.isWhitespace) }) { return true }
        let letters = window.filter(\.isLetter)
        return letters == other.window.filter(\.isLetter) && (!letters.isEmpty || window == other.window)
    }
}

/// What can be acted on in the front window, as read through accessibility.
public struct ElementList: Equatable, Sendable {
    /// Nothing is known about the screen.
    static let nothing = ElementList(app: nil, elements: [])

    public let app: FrontApp?
    /// The order they are listed in: what an open menu, sheet or dialog holds first, then by position.
    public let elements: [ScreenElement]
    /// Whether some were left out, for want of room or time.
    public let isCut: Bool
    /// Whether a field for a personal detail was filled in, such as an email or home address.
    public var hasPersonalDetails = false
    /// What the numbers in it stand for.
    private(set) var memory = ListMemory()

    public init(app: FrontApp?, elements: [ScreenElement], isCut: Bool = false) {
        self.app = app
        self.elements = elements
        self.isCut = isCut
    }

    func remembering(_ memory: some Sendable) -> ElementList {
        var next = self
        next.memory = ListMemory(memory)
        return next
    }
}

/// What the numbers in a list stand for. Only the reader that made the list can look inside. Lists are compared without it.
struct ListMemory: Equatable, Sendable {
    let value: (any Sendable)?

    init(_ value: (any Sendable)? = nil) { self.value = value }

    static func == (one: ListMemory, other: ListMemory) -> Bool { true }
}

public enum ListLimits {
    public static let elements = 80
    /// Of the whole list as text.
    public static let characters = 4_000
    public static let nameCharacters = 40
    public static let valueCharacters = 40
    /// Nodes of the accessibility tree looked at, at most.
    public static let nodes = 1_500
    /// A look returns what it has by then, and says that it is cut.
    public static let readTime: Duration = .milliseconds(150)
    /// Of that, for telling controls with the same name apart.
    static let besideTime: Duration = .milliseconds(30)
}
