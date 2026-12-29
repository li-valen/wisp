/// What Wisp says of a guide by itself. Everything else is Claude's.
public enum GuideSayings {
    /// "One step back" at the very beginning.
    public static let atTheFirstStep = "This is the first step."

    /// "How many more?" Only what is known: Claude looks a few steps ahead, and there may be more after them.
    public static func howMany(in course: GuideCourse) -> String {
        let here = "This is step \(course.step?.number ?? 1)"
        switch course.ahead.count {
        case 0: return "\(here). I can't see yet how many are left."
        case 1: return "\(here), and I know of one more."
        case let count: return "\(here), and I know of \(count) more."
        }
    }
}
