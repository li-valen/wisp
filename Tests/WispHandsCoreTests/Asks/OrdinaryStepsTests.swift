import XCTest
@testable import WispHandsCore

/// A question too many is a mistake as well. None of the steps in `OrdinarySteps` asked before Wisp knew prices, signatures and restarts, and none may ask now.
final class OrdinaryStepsTests: XCTestCase {
    func testNoOrdinaryStepAsks() {
        let steps = OrdinarySteps.all
        let asking = steps.compactMap { step -> String? in
            // Nobody has asked for anything that changes the Mac.
            let changes = RiskJudge.changes(by: step.command, in: step.context, typed: "")
            let change = GivenYes().missing(changes, asked: .nothing) { "" }
            guard RiskJudge.risk(of: HandStep(step.command), in: step.context, typed: "") != nil || change != nil else { return nil }
            return "\(step.context.kind.map { "\($0)" } ?? "box") “\(step.context.name)\(step.command.typedText)” in \(step.context.app?.name ?? "")"
        }
        print("COUNTED \(steps.count) ordinary steps, \(asking.count) of them ask")
        XCTAssertGreaterThan(steps.count, 1_000)
        XCTAssertEqual(asking, [])
    }

    /// Asking an app for the text around a button takes time. It is only done for the names that it can say something about.
    func testHardlyAnyOfThemLooksAround() {
        let looking = OrdinarySteps.all.filter { RiskJudge.needs($0.command, in: $0.context).dialog }
        let names = Set(looking.filter { $0.command.typedText.isEmpty && $0.context.kind?.isText != true }.map { $0.context.name.lowercased() })
        XCTAssertEqual(names.subtracting([
            // As before.
            "ok", "yes", "confirm", "continue", "delete", "remove", "subscribe", "replace all", "find and replace…",
            // New: they say yes to what stands above them, or may restart the Mac.
            "agree", "i agree", "accept", "agree and continue", "yes, continue", "restart", "shut down",
        ]), [])
    }
}
