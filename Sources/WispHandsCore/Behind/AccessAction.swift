/// What some elements do by themselves besides being pressed, whoever is in front. The raw values are the names that macOS has for it.
public enum AccessAction: String, CaseIterable, Sendable {
    /// What a double click does.
    case open = "AXOpen"
    /// What a click with the right button does.
    case showMenu = "AXShowMenu"
    /// What Return does in a field.
    case confirm = "AXConfirm"
    /// Chooses an item of a menu.
    case pick = "AXPick"
    case increment = "AXIncrement", decrement = "AXDecrement"
    /// Puts a window over the others of its app.
    case raise = "AXRaise"
}
