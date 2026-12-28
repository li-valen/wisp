import WispHandsCore

/// Which apps nobody at the door may see or use. This is the one place that is asked: before a look goes out, before steps begin, and before each
/// step that sets something off, also those of a task in words.
///
/// Password managers belong into `LeftOutApps`, which the pictures and the list go by as well. "Only this app" and "never that one"
/// belong into `leavesOut`.
struct DoorSight {
    static let refusal = HandsFailure.system("Wisp leaves that app alone")

    var leavesOut: @MainActor (FrontApp) -> Bool = { LeftOutApps.contains($0.bundleID) }

    /// - Parameter app: What the person has in front, or what the steps are about.
    @MainActor
    func refusal(for app: FrontApp?) -> DoorReport? {
        guard let app, leavesOut(app) else { return nil }
        return DoorReport("\(app.name) is in front, and Wisp hands out nothing of it. Ask the person to bring another app to the front.", hasFailed: true)
    }

    typealias FrontApp = WispHandsCore.FrontApp
}
