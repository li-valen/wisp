import AppKit
import ApplicationServices
import WispHandsCore

/// Puts an app back in front. Closures, so that tests change nothing.
struct FrontSwitch: Sendable {
    /// How long macOS gets for the ordinary way. It may ignore it, because Wisp is not the active app.
    static let wait: Duration = .milliseconds(100)

    let front: @Sendable () -> pid_t?
    let activate: @Sendable (pid_t) -> Void
    /// The same through accessibility.
    let push: @Sendable (pid_t) throws -> Void
    var sleep = InputRunner.exactSleep

    static let none = FrontSwitch(front: { nil }, activate: { _ in }, push: { _ in })
    static let live = FrontSwitch(
        front: { NSWorkspace.shared.frontmostApplication?.processIdentifier },
        activate: { NSRunningApplication(processIdentifier: $0)?.activate() },
        push: { try MacDesktop.root(of: $0).set(kAXFrontmostAttribute, to: kCFBooleanTrue) }
    )

    /// Not if the person has gone to a third app meanwhile.
    func give(to app: pid_t) async {
        let before = front()
        guard before != app else { return }
        activate(app)
        do { try await sleep(Self.wait) } catch {
            // The task was stopped. They get their app back all the same.
        }
        guard front() == before else { return }
        do { try push(app) } catch {
            // It has quit, or does not answer. Then what is in front stays there, for them to see.
        }
    }
}
