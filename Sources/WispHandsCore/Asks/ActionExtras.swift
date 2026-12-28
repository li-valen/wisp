/// What else is known about the thing that a step touches.
struct ActionExtras: Equatable, Sendable {
    /// Whether the person has let Wisp sign in this window already. A document can have ten places for it.
    var hasSigned = false
}
