/// Where something from an earlier picture is now.
public enum TrackedPlace: Equatable, Sendable {
    /// Found, this many pixels further right and further down. Zero for both when it has not moved.
    case found(right: Int, down: Int)
    /// Gone, covered, or it looks the same as something else, so any answer would be a guess.
    case lost
}
