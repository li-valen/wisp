import Darwin
import WispHandsCore

/// The app that somebody at the door runs in, such as the terminal with Claude Code. They must not click or type there: that would be a way to
/// answer their own questions in the person's name.
struct DoorHost: Equatable {
    static let refusal = HandsFailure.system("that is the window you were asked from, and only the person clicks and types there")
    private static let mostParents = 32

    /// The program itself and everything that it was started by.
    let processes: Set<Int32>
    /// What the app is called by macOS. Some terminals start their shells through a helper, which hides who the parents are.
    let bundleID: String?

    init(processes: Set<Int32>, bundleID: String? = nil) { (self.processes, self.bundleID) = (processes, bundleID) }
    init(of process: pid_t?, bundleID: String?) { self.init(processes: process.map(Self.line) ?? [], bundleID: bundleID) }

    func contains(_ app: WispHandsCore.FrontApp?) -> Bool {
        guard let app else { return false }
        return app.pid.map(processes.contains) == true || bundleID != nil && app.bundleID == bundleID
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
