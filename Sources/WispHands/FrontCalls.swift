/// When to call an app to the front that has started behind everything. One that starts slowly cannot come at first, and macOS may ignore any of it.
///
/// Opening it once more is what works best, but it also tells an app without a window to open one. While a slow one is still busy with its first, that
/// could become two. So that is done once, and again only when there is a window.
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

    /// Looks after the first one, and from then on after its window has come up.
    private static let calls: Set<Int> = [half, 50, 100, 200, 300]
    /// Half a second.
    private static let half = 25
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
        if isReadyNow { return .again }
        guard Self.calls.contains(waited) else { return .notNow }
        return windowAt == nil && looks > Self.half ? .politely : .again
    }
}
