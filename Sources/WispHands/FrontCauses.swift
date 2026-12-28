import Foundation
import WispHandsCore

/// What macOS says about an app, without asking that.
struct RunningApp: Equatable, Sendable {
    let name: String, bundleID: String
    /// Nil if nobody knows.
    var launched: ContinuousClock.Instant?
}

/// What a task has done that can bring an app to the front. Whatever is not certain to come from it is left where it is: somebody may be calling.
struct FrontCauses: Sendable {
    private struct Step {
        let begin: ContinuousClock.Instant
        /// Nil as long as it is under way.
        var end: ContinuousClock.Instant?
        /// A link, or "open". These open something for certain, and all others may.
        let isLink: Bool
    }

    /// Those that the task works in or has opened.
    private var own: Set<pid_t> = []
    /// The last ones that can open something, for as long as an app may take to start.
    private var steps: [Step] = []
    /// Until when whatever comes was asked for by them.
    private var welcome: ContinuousClock.Instant?

    // MARK: - Noting

    func working(in app: pid_t?) -> FrontCauses {
        guard let app, !own.contains(app) else { return self }
        return changed { $0.own.insert(app) }
    }

    func beginning(_ command: HandCommand, isLink: Bool, at now: ContinuousClock.Instant = .now) -> FrontCauses {
        guard command.mayBringSomethingUp else { return self }
        return changed { $0.steps = steps.filter { $0.begin > now - HandsTiming.start } + [Step(begin: now, isLink: isLink)] }
    }

    func ending(at now: ContinuousClock.Instant = .now) -> FrontCauses {
        guard let last = steps.last, last.end == nil else { return self }
        return changed { $0.steps = steps.dropLast() + [Step(begin: last.begin, end: now, isLink: last.isLink)] }
    }

    func welcoming(until moment: ContinuousClock.Instant) -> FrontCauses { changed { $0.welcome = moment } }

    private func changed(_ change: (inout FrontCauses) -> Void) -> FrontCauses {
        var next = self
        change(&next)
        return next
    }

    // MARK: - Asking

    /// Whether the task has brought this app to the front.
    /// - Parameters:
    ///   - came: When it was seen there first.
    ///   - sinceSwitch: How long ago the person did something that can change apps or start one.
    func include(_ app: pid_t, _ known: RunningApp?, at came: ContinuousClock.Instant, sinceSwitch: Duration) -> Bool {
        if let welcome, came < welcome { return false }
        if own.contains(app) { return true }
        guard let known else { return false }
        let kind = ComingApps.kind(of: known.name, known.bundleID)
        if kind == .call { return false }
        // One that has just started was brought by what was done right before that, however long it has taken.
        let moment = known.launched.flatMap { $0 > came - HandsTiming.start ? $0 : nil } ?? came
        guard let step = steps.last(where: { $0.begin <= moment }), step.end.map({ moment <= $0 + HandsTiming.effect }) ?? true else { return false }
        if kind != nil, !step.isLink { return false }
        return sinceSwitch > (step.begin - HandsTiming.before).duration(to: came)
    }
}

extension HandCommand {
    var opensSomething: Bool {
        switch self {
        case .open, .focus: true
        case .click, .type, .key, .scroll, .drag, .wait, .menu, .done: false
        }
    }
}
