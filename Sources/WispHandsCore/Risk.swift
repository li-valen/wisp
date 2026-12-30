import CoreGraphics

/// The four things Wisp asks about before it does them, while the switch "Ask before risky steps" is on. Nothing else asks.
/// Raw values are the words Claude may put at the end of an "@do" line.
public enum Risk: String, CaseIterable, Sendable {
    /// Sends or publishes something to other people.
    case send = "sends"
    /// Deletes something that cannot be brought back. Moving to the Trash is not one of these.
    case delete = "deletes"
    /// Spends or moves money.
    case pay = "pays"
    /// Hands in a form with the user's personal details. Filling it in does not ask.
    case submit = "submits"
}

public struct HandsSettings: Equatable, Sendable {
    public let askBeforeRisky: Bool
    /// The setting "Head start": look for the next turn while the screen still settles after the last one.
    public var looksAhead = false
    /// What they asked for themselves, of what changes the Mac. That needs no question.
    public var asked = AskedChanges.nothing
    /// Whether an app or page that a step opens may come over what they are looking at.
    public var showing = Showing.atOnce
    /// Whether a step may put something on the clipboard while the person goes on working: their words ask for it, or the steps are their own.
    public var mayCopy = true
    /// Whether something may go for good without a question, once that is turned off: their words ask for it, or the steps are their own.
    public var mayLose = true
    /// Whether their own words ask for something that a reflex may be needed for: `ReflexWords`. Never for somebody else.
    public var mayReflex = false
    /// The same for a game or puzzle with rules: `SolverWords`.
    public var solving: SolvingHelp?
    /// The same if none of their words say so, and the title of a window that a step has opened does.
    public var solvingOnceSeen: SolvingHelp?
    /// Whether an answer that is only an excuse is asked for once more. Not while hints are given: "where would you look?" is one.
    public var catchesExcuses = true

    public init(askBeforeRisky: Bool = true) {
        self.askBeforeRisky = askBeforeRisky
    }

    /// With what they have asked for since, in the middle of the task. Nothing of what they wanted before is taken back by that.
    func adding(_ later: HandsSettings) -> HandsSettings {
        var next = self
        next.asked = later.asked.following(asked)
        // Something to do makes the page a tool that was only looked at, and a question in between shows nothing.
        if later.showing == .atOnce || later.showing == .atTheEnd && showing == .ifTheyRest { next.showing = later.showing }
        (next.mayCopy, next.mayLose, next.mayReflex) = (mayCopy || later.mayCopy, mayLose || later.mayLose, mayReflex || later.mayReflex)
        next.solving = solving ?? later.solving
        return next
    }
}

/// When something that a step opens may come to the front. Never over somebody who has gone on with something else, whatever this says.
public enum Showing: Equatable, Sendable {
    /// Their words ask to see it: `SeeingWords`.
    case atOnce
    /// They want to know something: `SeeingWords.asksToKnow`. It comes for somebody who looks on, and is marked there. Whoever has gone on with something else
    /// gets a board, and it stays behind.
    case ifTheyRest
    /// It is only a tool for what they want, so it is used behind. If opening it turns out to be all, it comes forward at the end.
    case atTheEnd
    /// Nobody at the Mac has asked for it.
    case never
}

/// What a command is about to touch, read right before it runs. `RiskJudge` decides from this. Never logged.
public struct ActionContext: Equatable, Sendable {
    public let app: FrontApp?
    /// The element under the target, or for typing and keys the one with the focus.
    public let kind: ElementKind?
    public let name: String
    /// The title and text of the sheet or dialog around it, or "".
    public let dialog: String
    /// Whether the same window has a filled-in field for a personal detail, such as an email or home address.
    public private(set) var hasPersonalDetails: Bool
    /// Whether this task has seen or typed one in the same app before, and nothing was handed in since. Counts for a button that says so,
    /// and not for Return, which does something in every field.
    private(set) var hadPersonalDetails = false
    /// What Return presses in the window or sheet in front, by name, or "".
    var defaultButton = ""
    /// What stands on the line of a terminal, whoever put it there. Nil when that cannot be read.
    var line: String?
    /// Whether it is something to press that says nothing about itself, such as an icon without a name.
    var isUnnamed = false
    /// Of the shortcut of a menu item, such as "V".
    var letter: String?
    /// Where a link leads. A page that was not read says it nowhere else.
    var address: String?
    /// Whether what has the focus is in another window of the app than the one of the task, so that nothing is known about it.
    var isFocusElsewhere = false
    /// Whether this task has typed a text in the same app since it last sent something there.
    private(set) var hasTyped = false
    /// What has the focus, for typing and keys.
    var focus: FocusMark?
    /// How the text begins that stands in it, or nil without one. Never logged, shown or told.
    var draft: String?
    var extras = ActionExtras()

    public init(
        app: FrontApp? = nil, kind: ElementKind? = nil, name: String = "", dialog: String = "",
        hasPersonalDetails: Bool = false
    ) {
        self.app = app
        self.kind = kind
        self.name = name
        self.dialog = dialog
        self.hasPersonalDetails = hasPersonalDetails
    }

    // A yes for the one is a yes for the other only in the same chat, tab or document. While the question is open, the person may go to another
    // one, where the field has the same name. What is not known on both sides says nothing.

    /// Whether that is what had the focus when the step was aimed at. True if nothing is known about it.
    public func hadFocus(_ element: some Hashable & Sendable) -> Bool { focus.map { $0 == FocusMark(element) } ?? true }

    func hasSameFocus(as other: ActionContext) -> Bool { focus.flatMap { focus in other.focus.map { $0 == focus } } ?? true }
    /// Some apps have one field and one title for all their chats, and only the text in it is another one. What has just been typed may
    /// still have been on its way there.
    func hasSameDraft(as other: ActionContext) -> Bool { other.draft.map { (draft ?? "").hasPrefix($0) } ?? true }
    func showsSame(as other: ActionContext) -> Bool { app.flatMap { app in other.app.map(app.showsSame) } ?? true }

    /// Whether a text goes to where the other one went. Not every app names what has the focus.
    func isSameField(as other: ActionContext) -> Bool {
        guard app.flatMap({ app in other.app.map(app.isSame) }) ?? true else { return false }
        return focus.flatMap { focus in other.focus.map { $0 == focus } } ?? (kind == other.kind && name == other.name)
    }

    /// Whether nothing around has changed. The title of the window may, and does when mail comes.
    func isSamePlace(as other: ActionContext) -> Bool {
        let isSameApp = app.map { app in other.app.map(app.isSame) ?? false } ?? (other.app == nil)
        return isSameApp && kind == other.kind && name == other.name && dialog == other.dialog && extras.shortcut?.name == other.extras.shortcut?.name
    }

    /// Whether it is the same thing under a pixel. Numbers may change: many names count or show a time.
    func isSameThing(as other: ActionContext) -> Bool {
        kind == other.kind && name.filter { !$0.isNumber } == other.name.filter { !$0.isNumber }
    }

    /// As if the item were chosen that the shortcut stands for. Nil without one.
    var onShortcut: ActionContext? {
        guard let shortcut = extras.shortcut else { return nil }
        var item = ActionContext(app: app, kind: .item, name: shortcut.name, dialog: dialog, hasPersonalDetails: hasPersonalDetails)
        (item.hadPersonalDetails, item.hasTyped, item.extras) = (hadPersonalDetails, hasTyped, extras)
        return item
    }

    /// With what the task has done in the app before. The app may not show it yet, or not any more, as on the last page of a form.
    func after(fillingIn hasFilledIn: Bool, onAnEarlierPage: Bool = false, typing hasTyped: Bool = false) -> ActionContext {
        var next = self
        (next.hasPersonalDetails, next.hadPersonalDetails, next.hasTyped) = (hasPersonalDetails || hasFilledIn, onAnEarlierPage, hasTyped)
        return next
    }
}

/// Tells whether something is the very same element. Only the reader that made it knows which one.
struct FocusMark: Equatable, @unchecked Sendable {  // holds a `Node`, which is Sendable, and never changes
    private let element: AnyHashable

    init(_ element: some Hashable & Sendable) { self.element = AnyHashable(element) }

    func element<Node: AccessNode>(as kind: Node.Type) -> Node? { element.base as? Node }
}

/// What the user is asked before a risky step, or before one that may come from a web page and not from them.
public struct RiskQuestion: Equatable, Sendable {
    /// Nil if nothing about the step itself is risky, but Claude has read a page and nobody can tell who wants this.
    public let risk: Risk?
    /// The app it happens in, or "" when it is not known.
    public let app: String
    /// The button or key that does it.
    public let name: String
    /// The title of the window, if something is sent: "Send" and "Return" say nothing about whom it goes to. Otherwise "".
    public internal(set) var window: String
    /// Where it happens, in Quartz points, so that the question comes up on that screen. Nil when that is not known.
    public let place: CGPoint?
    /// Whether something else lies in front of it, so that they cannot see what they would allow.
    public let isCovered: Bool
    public var note = RiskNote()
    /// Another program that wants it. Nil for the person's own tasks.
    public var asker: String?

    public init(risk: Risk?, app: String, name: String, window: String = "", place: CGPoint? = nil, isCovered: Bool = false) {
        self.isCovered = isCovered
        self.risk = risk
        self.app = app
        self.name = name
        self.window = window
        self.place = place
    }

    public var text: String {
        if let ending { return "\(sender)\(what) \(ending). Go ahead?" }
        let place = (app.isEmpty ? "" : " in \(app)") + (window.isEmpty ? "" : " (\(window))")
        guard let risk else { return "\(sender)Wisp has just read a web page and can't tell whether you want this: “\(name)”\(place). Go ahead?" }
        return "\(sender)“\(name)”\(place) \(Self.consequence(of: risk)). Go ahead?"
    }

    private static func consequence(of risk: Risk) -> String {
        switch risk {
        case .send: return "sends this"
        case .delete: return "deletes this for good"
        case .pay: return "spends money"
        case .submit: return "hands in your details"
        }
    }
}
