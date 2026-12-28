import WispHandsCore

/// Which apps nobody at the door may see or use. This is the one place that `look` and `steps` ask before anything goes out or is done.
///
/// Password managers belong into `LeftOutApps`, which the pictures and the list go by as well. "Only this app" and "never that one"
/// belong into `leavesOut`. A task in words needs neither: it goes the way of every question, where the same apps are missing.
struct DoorSight {
    var leavesOut: @MainActor (FrontApp) -> Bool = { LeftOutApps.contains($0.bundleID) }

    /// - Parameter app: What the person has in front, or what the steps are about.
    @MainActor
    func refusal(for app: FrontApp?) -> DoorReport? {
        guard let app, leavesOut(app) else { return nil }
        return DoorReport("\(app.name) is in front, and Wisp hands out nothing of it. Ask them to bring another app to the front.", hasFailed: true)
    }

    typealias FrontApp = WispHandsCore.FrontApp
}
