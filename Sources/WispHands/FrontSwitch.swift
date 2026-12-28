import AppKit
import ApplicationServices
import WispHandsCore

/// Puts an app back in front. Closures, so that tests change nothing.
struct FrontSwitch: Sendable {
    /// How long macOS gets for it, and how often to look.
    private static let wait: Duration = .milliseconds(100), look: Duration = .milliseconds(10)

    let front: @Sendable () -> pid_t?
    /// Through accessibility.
    let push: @Sendable (pid_t) throws -> Void
    /// The ordinary way. macOS may ignore it, because Wisp is not the active app.
    let activate: @Sendable (pid_t) -> Void
    /// Gives the keys to one of the windows of an app, by its number.
    let bringUp: @Sendable (pid_t, Int) throws -> Void
    /// The number of the window that an app names as the one with its keys, whether or not it is in front. Nil when it does not say.
    let named: @Sendable (pid_t) -> Int?
    /// Has an app that need not be in front name another one of its windows, which then lies over the others.
    let giveKeys: @Sendable (pid_t, Int) throws -> Void
    /// What macOS knows of an app. Nil if it has quit.
    var running: @Sendable (pid_t) -> RunningApp? = { _ in nil }
    var sleep = InputRunner.exactSleep

    static let none = FrontSwitch(front: { nil }, push: { _ in }, activate: { _ in }, bringUp: { _, _ in }, named: { _ in nil }, giveKeys: { _, _ in })
    static let live = FrontSwitch(
        front: { NSWorkspace.shared.frontmostApplication?.processIdentifier },
        push: { try MacDesktop.root(of: $0).set(kAXFrontmostAttribute, to: kCFBooleanTrue) },
        activate: { NSRunningApplication(processIdentifier: $0)?.activate() }, bringUp: { try MacDesktop.bringUp($1, of: $0) },
        named: { MacDesktop.namedWindow(of: $0) }, giveKeys: { try MacDesktop.giveKeys(to: $1, of: $0) }, running: { pid in
            NSRunningApplication(processIdentifier: pid).map { app in
                let age = app.launchDate.map { Date.now.timeIntervalSince($0) }
                return RunningApp(name: app.localizedName ?? "", bundleID: app.bundleIdentifier ?? "", launched: age.map { .now - .seconds($0) })
            }
        }
    )

    /// Another window of the app in front has come up over theirs.
    func give(_ window: Int, of app: pid_t) {
        do { try bringUp(app, window) } catch {
            // It has been closed, or the app does not answer. Then the keys stay where they are.
        }
    }

    /// Returns once it is there. The ordinary way comes second: in a test it said yes and did nothing. Not if the person has gone to a third
    /// app meanwhile.
    func give(to app: pid_t) async {
        let before = front()
        guard before != app else { return }
        do { try push(app) } catch {
            // It has quit, or does not answer. macOS may still bring it up.
        }
        if await isGone(before) { return }
        activate(app)
        _ = await isGone(before)
    }

    private func isGone(_ before: pid_t?) async -> Bool {
        for _ in 0..<Int(Self.wait / Self.look) {
            if front() != before { return true }
            do { try await sleep(Self.look) } catch {
                // The task was stopped. They get their app back all the same.
            }
        }
        return front() != before
    }
}
