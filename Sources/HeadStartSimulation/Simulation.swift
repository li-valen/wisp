import Foundation
import HeadStartCore
import HeadStartFakes

/// Prints how much sooner things happen with a head start. SIMULATED: the clock, the Mac and Claude are made up, and the times
/// they take are the ones in `Scene.Assumed`. Only the decisions are those of the real code.
@main
struct Simulation {
    /// Dollars for a million tokens of Claude Sonnet 5.6, from Anthropic's price list as of December 2026.
    private static let price = (input: 2.0, output: 10.0)

    @MainActor
    static func main() async throws {
        print("SIMULATED, not measured. Seconds after letting go of the keys, without -> with a head start.\n")
        try await printQuestions()
        try await printTasks()
        try await printTrouble()
        try await printTurns()
    }

    @MainActor
    private static func printQuestions() async throws {
        print("Right guess, by the time between the last live word and letting go")
        for linger in Scene.lingers { try await compare(.question(linger: linger), title: "let go after \(seconds(linger))") }
        print("\nThe same, if only the transcript decides and words come 0.30 apart")
        try await compare(.question(linger: .milliseconds(800)), title: "let go after 0.80", hearsVoice: false)
    }

    @MainActor
    private static func printTasks() async throws {
        print("\n\"Open notes and write milk and eggs\", let go after 0.80")
        let linger = Duration.milliseconds(800)
        try await compare(.task(linger: linger, notes: nil), title: "guess only")
        try await compare(.task(linger: linger, notes: true), title: "Notes is running")
        try await compare(.task(linger: linger, notes: false), title: "Notes is not running")
        try await compare(.task(linger: .milliseconds(200), notes: true), title: "running, let go after 0.20")
    }

    @MainActor
    private static func printTrouble() async throws {
        print("\nOther holds")
        for scene in [Scene.pauseThenMore, .importantWord, .correction, .lostConnection] {
            try await compare(scene, title: scene.name)
        }
    }

    @MainActor
    private static func compare(_ scene: Scene, title: String, hearsVoice: Bool = true) async throws {
        let before = try await scene.play(isOn: false)
        let after = try await scene.play(isOn: true, hearsVoice: hearsVoice)
        let wasted = after.record.wasted
        let dollars = (Double(wasted.input) * price.input + Double(wasted.output) * price.output) / 1_000_000
        let cost = wasted == .none ? "nothing wasted"
            : "wasted \(wasted.input) in, \(wasted.output) out, $" + String(format: "%.4f", dollars)
        print("  " + title.padding(toLength: 28, withPad: " ", startingAt: 0)
            + "first text " + pair(before.firstText, after.firstText)
            + "  sentence " + pair(before.firstSentence, after.firstSentence)
            + "  action " + pair(before.firstAction, after.firstAction)
            + "  \(after.usedGuess ? "guess used" : "asked anew"), \(cost)")
    }

    private static func pair(_ before: Duration?, _ after: Duration?) -> String {
        guard let before, let after else { return "-".padding(toLength: 22, withPad: " ", startingAt: 0) }
        let text = "\(seconds(before)) -> \(seconds(after)) (\(seconds(after - before, signed: true)))"
        return text.padding(toLength: 22, withPad: " ", startingAt: 0)
    }

    private static func seconds(_ time: Duration, signed: Bool = false) -> String {
        String(format: signed ? "%+.2f" : "%.2f", time / .seconds(1))
    }

    // MARK: - Between two turns

    @MainActor
    private static func printTurns() async throws {
        print("\nBetween two turns: seconds from the last step landing to the next request")
        let cases: [(String, replyEnds: Int, changes: Int?)] = [
            ("reply ends at once, screen quiet", 0, nil), ("reply ends 0.04 later", 40, nil),
            ("Claude writes 0.30 more", 300, nil), ("Claude writes 0.50 more", 500, nil),
            ("screen still moves for 0.10", 0, 100), ("moves for 0.10, writes 0.50 more", 500, 100),
        ]
        for (name, replyEnds, changes) in cases {
            let before = try await nextTurn(replyEnds: replyEnds, changes: changes, isOn: false)
            let after = try await nextTurn(replyEnds: replyEnds, changes: changes, isOn: true)
            print("  " + name.padding(toLength: 36, withPad: " ", startingAt: 0) + pair(before, after))
        }
    }

    @MainActor
    private static func nextTurn(replyEnds: Int, changes: Int?, isOn: Bool) async throws -> Duration {
        let quiet = 120
        let clock = VirtualClock()
        let turn = ScriptedTurn(clock: clock)
        let start = Duration.milliseconds(60)
        turn.settlesAt = max(.milliseconds(quiet), start + .milliseconds(changes.map { $0 + quiet } ?? 0))
        let overlap = turn.overlap(isOn: isOn)
        // The app reports the step itself, and it lands a little later.
        overlap.stepBegins()
        turn.lastChange = .zero
        await clock.run(until: start)
        overlap.stepLanded(isLast: true)
        if let changes, changes <= replyEnds {
            await clock.run(until: start + .milliseconds(changes))
            turn.lastChange = clock.now
        }
        await clock.run(until: start + .milliseconds(replyEnds))
        overlap.replyEnded()
        let looking = Task { (try await overlap.nextLook(), clock.now) }
        if let changes, changes > replyEnds {
            await clock.run(until: start + .milliseconds(changes))
            turn.lastChange = clock.now
        }
        await clock.run(until: .seconds(10))
        return try await looking.value.1 - start
    }
}
