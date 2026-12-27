/// The four things Wisp asks about before it does them, while `HandsSettings.askBeforeRisky` is on. Nothing else asks.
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
    /// Where the app keeps the setting in UserDefaults. A missing value means on.
    public static let askBeforeRiskyKey = "askBeforeRisky"

    public let askBeforeRisky: Bool

    public init(askBeforeRisky: Bool = true) {
        self.askBeforeRisky = askBeforeRisky
    }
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
    public let hasPersonalDetails: Bool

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
}

/// What the user is asked before a risky step.
public struct RiskQuestion: Equatable, Sendable {
    public let risk: Risk
    /// The app it happens in, or "" when it is not known.
    public let app: String
    /// The button or key that does it.
    public let name: String

    public init(risk: Risk, app: String, name: String) {
        self.risk = risk
        self.app = app
        self.name = name
    }

    public var text: String {
        let place = app.isEmpty ? "" : " in \(app)"
        return "“\(name)”\(place) \(consequence). Go ahead?"
    }

    private var consequence: String {
        switch risk {
        case .send: return "sends this"
        case .delete: return "deletes this for good"
        case .pay: return "spends money"
        case .submit: return "hands in your details"
        }
    }
}
