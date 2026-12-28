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

/// Asks before each step whether it may be done there.
struct GuardedHands: HandsActing {
    let hands: any HandsActing
    let refusal: @MainActor @Sendable (HandCommand, Aim) -> HandsFailure?

    func perform(_ command: HandCommand, aim: Aim, through gate: InputGate) async throws -> HandsEffect {
        try await perform(command, aim: aim, mayTakeFront: true, through: gate)
    }

    func perform(_ command: HandCommand, aim: Aim, mayTakeFront: Bool, through gate: InputGate) async throws -> HandsEffect {
        if let refusal = await refusal(command, aim) { throw refusal }
        return try await hands.perform(command, aim: aim, mayTakeFront: mayTakeFront, through: gate)
    }

    func giveFront(to app: WispHandsCore.FrontApp) async { await hands.giveFront(to: app) }
}

extension HandsTools {
    func guarded(_ refusal: @escaping @MainActor @Sendable (HandCommand, Aim) -> HandsFailure?) -> HandsTools {
        HandsTools(
            listing: listing, hands: GuardedHands(hands: hands, refusal: refusal), settling: settling, watcher: watcher, poster: poster,
            person: person, prepare: prepare
        )
    }
}

extension Door {
    /// Nil for everything that Wisp does for the person themselves.
    func refusal(of command: HandCommand, at aim: Aim) -> HandsFailure? {
        guard isAsking, let current, command.setsSomethingOff, let app = aim.context.app else { return nil }
        return current.host.contains(app) ? DoorHost.refusal : sight.leavesOut(app) ? DoorSight.refusal : nil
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
