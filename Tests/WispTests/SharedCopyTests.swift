import Foundation
import WispCore
import XCTest
@testable import Wisp

/// A copy that is handed out reaches Claude with the person's own key alone.
@MainActor
final class SharedCopyTests: PlanTestCase {
    func testOnlyACopyThatSaysSoIsWithoutThePlan() {
        XCTAssertTrue(BuildKind(info: [:]).offersPlan)
        XCTAssertTrue(BuildKind(info: [BuildKind.planKey: true]).offersPlan)
        XCTAssertFalse(BuildKind(info: [BuildKind.planKey: false]).offersPlan)
    }

    func testWithoutThePlanItIsAlwaysTheKey() {
        XCTAssertEqual(ConnectionState(offersPlan: false).kind, .apiKey)
        XCTAssertEqual(ConnectionState(offersPlan: false, choice: .plan, plan: .ready).kind, .apiKey)
        XCTAssertEqual(ConnectionState(offersPlan: false).missing, .missingKey)
        XCTAssertTrue(ConnectionState(offersPlan: false, key: .saved).isReady)
    }

    func testNobodyAsksClaudeCodeForASignIn() async throws {
        let defaults = try XCTUnwrap(UserDefaults(suiteName: folder.appending(path: "settings").path))
        defaults.set(ConnectionKind.plan.rawValue, forKey: "connection")
        let connector = Connector(
            setup: try setup(), keyStore: KeyStore(read: { nil }, save: { _ in }, delete: {}), defaults: defaults, offersPlan: false
        )

        connector.checkPlan()
        connector.refreshPlan()
        await connector.finishPlanCheck()

        XCTAssertFalse(connector.state.isCheckingPlan)
        XCTAssertNil(connector.state.plan)
        XCTAssertTrue(connector.current is KeyConnection)
    }
}
