/// What else is known about the thing that a step touches.
struct ActionExtras: Equatable, Sendable {
    /// The bundle id of the process that shows it, if that is not the app of the step.
    var host: String?
    var isInAppleMenu = false
    /// Whether the person has let Wisp sign in this window already. A document can have ten places for it.
    var hasSigned = false
}
