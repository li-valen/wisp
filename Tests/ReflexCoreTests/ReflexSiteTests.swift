import LiveWatchCore
import WispHandsCore
import XCTest
@testable import ReflexCore

/// A click on an ad opens another site in a tab of the same window, which has not moved and is not covered.
final class ReflexSiteTests: XCTestCase {
    private let app = FrontApp(name: "Chrome", bundleID: "com.google.Chrome", window: "Aim trainer", pid: 7, windowNumber: 3)

    private struct Opener: ReflexOpening {
        let world: GameWorld<AimGame>, hasLeft: @Sendable () -> Bool
        func getReady() {}
        func open(_ place: ReflexPlace, _ way: ReflexWay) async throws -> ReflexScene { ReflexScene(area: world.area, eyes: world, hasLeft: hasLeft) }
    }

    private func run(_ title: String, hasLeft: Bool) async -> ReflexReport {
        let world = GameWorld(AimGame()), app = app, screen = ScreenFrame(number: 1, pixelWidth: 800, pixelHeight: 500, frame: CGRect(x: 0, y: 0, width: 800, height: 500))
        let place = ReflexPlace(app: app, screen: screen, seen: nil, list: ElementList(app: app, elements: []))
        let now = FrontApp(name: app.name, bundleID: app.bundleID, window: title, pid: 7, windowNumber: 3)
        // Turns round and round, and asks for no time of the world, so that the watch beside it comes to its turn.
        return await Reflexes(opener: Opener(world: world, hasLeft: { hasLeft }), reader: world, clock: world).run(
            ReflexOrder(seconds: 60, words: "x", script: "for(t=Date.now();Date.now()-t<400;);"), at: place,
            ReflexWay(gate: InputGate(poster: Posted()), rest: HandsRest(), list: { ElementList(app: now, elements: []) })
        )
    }

    func testEndsOnAnotherSite() async {
        let report = await run("Win a phone", hasLeft: true)
        XCTAssertEqual(report.end, .refused(.otherSite))
    }

    func testGoesOnWhereOnlyTheTitleChanges() async {
        let report = await run("Aim trainer: 12 hits", hasLeft: false)
        XCTAssertEqual(report.end, .finished(say: nil))
    }
}
