/// When to call an app to the front that has started behind everything. One that starts slowly cannot come at first, and macOS may ignore any of it.
///
/// Often enough for a slow one, and no more: each call after the first tells an app without a window to open one.
struct FrontCalls {
    enum Call {
        case notNow
        /// The way that macOS may ignore, because Wisp is not the active app.
        case politely
        /// As if somebody had opened it once more.
        case again
        /// It has had its window for a while and still does not come, so it will not.
        case enough
    }

    /// Looks after the first one, and after its window has come up.
    private static let again: Set<Int> = [25, 50, 100, 200]
    /// Two seconds with a window.
    private static let patience = 100
    /// Asking for the windows costs more than everything else in a look.
    private static let looksPerWindow = 5

    private var looks = 0
    private var windowAt: Int?

    /// Call it once for each look at which it is wanted in front and is not there.
    mutating func next(hasWindow: () -> Bool) -> Call {
        defer { looks += 1 }
        let isReadyNow = windowAt == nil && looks % Self.looksPerWindow == 0 && hasWindow()
        if isReadyNow { windowAt = looks }
        let waited = looks - (windowAt ?? 0)
        if windowAt != nil, waited >= Self.patience { return .enough }
        if looks == 0 { return .politely }
        return isReadyNow || Self.again.contains(waited) ? .again : .notNow
    }
}
