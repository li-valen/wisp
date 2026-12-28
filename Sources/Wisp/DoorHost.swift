import Darwin
import WispHandsCore

/// The app that somebody at the door runs in, such as the terminal with Claude Code. They must not click or type there: that would be a way to
/// answer their own questions in the person's name.
struct DoorHost: Equatable {
    static let refusal = HandsFailure.system("that is the window you were asked from, and only the person clicks and types there")
    static let unknown = HandsFailure.system("nobody can tell whose window is there")
    private static let mostParents = 32

    /// The program itself and everything that it was started by.
    let processes: Set<Int32>
    /// What the app is called by macOS. Some terminals start their shells through a helper, which hides who the parents are.
    let bundleID: String?

    init(processes: Set<Int32>, bundleID: String? = nil) { (self.processes, self.bundleID) = (processes, bundleID) }
    init(of process: pid_t?, bundleID: String?) { self.init(processes: process.map(Self.line) ?? [], bundleID: bundleID) }

    func contains(_ app: WispHandsCore.FrontApp) -> Bool {
        app.pid.map(processes.contains) == true || bundleID != nil && app.bundleID == bundleID
    }

    /// A process and its parents up to the one that macOS has started.
    static func line(of process: pid_t) -> Set<Int32> {
        var (line, next): ([pid_t], pid_t?) = ([], process)
        while let one = next, one > 1, !line.contains(one), line.count < mostParents {
            line += [one]
            next = parent(of: one)
        }
        return Set(line)
    }

    private static func parent(of process: pid_t) -> pid_t? {
        var (question, info, size) = ([CTL_KERN, KERN_PROC, KERN_PROC_PID, process], kinfo_proc(), MemoryLayout<kinfo_proc>.stride)
        guard sysctl(&question, 4, &info, &size, nil, 0) == 0, size > 0 else { return nil }
        return info.kp_eproc.e_ppid
    }
}

extension Door {
    /// Why this step must not be done for somebody at the door. Nil for everything that Wisp does for the person themselves.
    ///
    /// A pixel is known by the app in front, although it can lie on a window beside it, and that is where the click lands. So everybody counts who
    /// would get something of the step, also at the far end of a drag.
    func refusal(of command: HandCommand, at aim: Aim, reaching others: GuardedHands.Others) async -> HandsFailure? {
        guard isAsking, let current, command.setsSomethingOff else { return nil }
        guard let others = await others() else { return DoorHost.unknown }
        let apps = others + [aim.context.app].compactMap { $0 }
        return apps.contains(where: current.host.contains) ? DoorHost.refusal : apps.contains(where: sight.leavesOut) ? DoorSight.refusal : nil
    }
}

private extension HandCommand {
    /// Looking further down and going to another app do no harm.
    var setsSomethingOff: Bool {
        switch self {
        case .click, .type, .key, .drag, .menu: true
        case .open, .focus, .scroll, .wait, .done: false
        }
    }
}
