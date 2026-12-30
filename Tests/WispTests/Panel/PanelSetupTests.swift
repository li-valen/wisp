import WispCore
import XCTest
@testable import Wisp

/// The setup is above everything while something is missing, and out of the way once it is done. It never moves while somebody looks at it.
@MainActor
final class PanelSetupTests: ShortcutAppCase {
    private static let keyIsSaved = "API key is saved", permissionsAreOn = "Permissions are on"

    func testADoneSetupIsNotInSight() async throws {
        let app = try app()
        app.isPanelOpen = true
        let texts = texts(in: panel(app))
        for text in [Self.keyIsSaved, Self.permissionsAreOn, "Remove"] { XCTAssertFalse(texts.contains(text), text) }
        app.isPanelOpen = false
        await app.shutdown()
    }

    /// The last step ends with a tick where the step was, and the next time it is gone.
    func testItStaysUntilThePanelCloses() async throws {
        let app = try app(key: nil)
        await app.connector.finishKeyCheck()
        app.isPanelOpen = true
        let window = panel(app)
        XCTAssertTrue(texts(in: window).contains("Open the Claude Console"))
        let isSaved = await app.checkAndSaveKey("sk-ant-new")
        XCTAssertTrue(isSaved)
        for text in [Self.keyIsSaved, Self.permissionsAreOn, "Hold Control and Option, and ask. Tap three times to talk without holding."] { XCTAssertTrue(texts(in: window).contains(text), text) }
        app.isShowingMore = true
        let more = texts(in: window)
        XCTAssertEqual(more.filter { $0 == Self.keyIsSaved }.count, 1, "Not twice")
        XCTAssertFalse(more.contains("Connection, API key"))
        app.isPanelOpen = false
        app.isPanelOpen = true
        XCTAssertFalse(texts(in: window).contains(Self.keyIsSaved))
        app.isPanelOpen = false
        await app.shutdown()
    }

    /// Whoever takes the key away under More goes on there. Once that is closed, the gap is said above everything else.
    func testAGapMadeUnderMoreStaysThereUntilMoreIsClosed() async throws {
        let app = try app()
        app.isPanelOpen = true
        (app.isShowingMore, app.rows.unfolded) = (true, [.connection])
        let window = panel(app)
        app.removeKey()
        let more = texts(in: window)
        XCTAssertEqual(more.filter { $0 == "Open the Claude Console" }.count, 1)
        XCTAssertFalse(app.rows.isSettingUp)
        app.isShowingMore = false
        XCTAssertEqual(texts(in: window).filter { $0 == "Open the Claude Console" }.count, 1)
        XCTAssertTrue(app.rows.isSettingUp)
        app.isPanelOpen = false
        await app.shutdown()
    }

    func testAKeyThatCannotBeReadIsNotHidden() async throws {
        let app = try app()
        XCTAssertFalse(app.needsSetup)
        app.permissions.isAccessibilityNeeded = false
        XCTAssertFalse(app.needsSetup)
        await app.shutdown()
        let without = try self.app(key: nil)
        await without.connector.finishKeyCheck()
        XCTAssertTrue(without.needsSetup)
        XCTAssertTrue(try self.app(permissions: PermissionReader(screen: { true }, microphone: { false }, speech: { true }, accessibility: { true })).needsSetup)
    }

    /// It is lit already, so nothing changes, and an answer goes on.
    func testAClickOnTheConnectionThatIsOnStopsNothing() async throws {
        let app = try app()
        StubAPI.pace = 0.2
        app.ask("Where is Save?")
        XCTAssertEqual(app.phase, .thinking)
        app.use(.apiKey)
        XCTAssertEqual(app.phase, .thinking)
        app.use(.plan)
        XCTAssertEqual(app.phase, .idle, "The answer came over the other one")
        await app.shutdown()
    }
}
