import XCTest
@testable import Wisp

/// "Open at login" with a macOS that is made up. Only `Senses.live` has the real one.
@MainActor
final class LoginItemTests: ShortcutAppCase {
    private struct Refused: Error {}

    /// What System Settings would show.
    @MainActor
    private final class MadeUpMac {
        var state = LoginService.State.off
        var stateAfterwards = LoginService.State.on
        var isRefusing = false
        var stateAfterRefusal: LoginService.State?
        var calls: [String] = []

        var service: LoginService {
            LoginService(
                state: { [unowned self] in state },
                register: { [unowned self] in
                    calls += ["register"]
                    if isRefusing {
                        state = stateAfterRefusal ?? state
                        throw Refused()
                    }
                    state = stateAfterwards
                },
                unregister: { [unowned self] in
                    calls += ["unregister"]
                    if isRefusing { throw Refused() }
                    state = .off
                },
                openSettings: { [unowned self] in calls += ["settings"] }
            )
        }
    }

    private let mac = MadeUpMac()

    func testNothingIsRegisteredBeforeSomebodyTurnsItOn() {
        let item = LoginItem(mac.service)
        item.refresh()
        XCTAssertFalse(item.isOn)
        XCTAssertNil(item.note)
        XCTAssertEqual(mac.calls, [])
        item.turn(on: true)
        XCTAssertTrue(item.isOn)
        XCTAssertNil(item.note)
        item.turn(on: false)
        XCTAssertFalse(item.isOn)
        XCTAssertEqual(mac.calls, ["register", "unregister"])
    }

    /// macOS keeps it, and the person can change it there.
    func testWhatSystemSettingsSaysCounts() {
        let item = LoginItem(mac.service)
        item.turn(on: true)
        mac.state = .off
        item.refresh()
        XCTAssertFalse(item.isOn)
        mac.state = .on
        item.turn(on: true)
        XCTAssertEqual(mac.calls, ["register"], "It is on already")
        XCTAssertTrue(item.isOn)
    }

    func testMacOSMayWantAYesFirst() {
        mac.stateAfterwards = .needsApproval
        let item = LoginItem(mac.service)
        item.turn(on: true)
        XCTAssertTrue(item.isOn, "The person wants it")
        XCTAssertEqual(item.note, "macOS waits for you to allow it.")
        item.openSettings()
        mac.state = .on
        item.refresh()
        XCTAssertNil(item.note)
        XCTAssertEqual(mac.calls, ["register", "settings"])
    }

    func testARefusalIsShown() {
        mac.isRefusing = true
        let item = LoginItem(mac.service)
        item.turn(on: true)
        XCTAssertFalse(item.isOn)
        XCTAssertEqual(item.note, "macOS did not take it. Add Wisp yourself.")
        mac.isRefusing = false
        item.turn(on: true)
        XCTAssertNil(item.note)
        mac.isRefusing = true
        item.turn(on: false)
        XCTAssertTrue(item.isOn)
        XCTAssertEqual(item.note, "macOS did not let go of it. Remove Wisp yourself.")
        item.refresh()
        XCTAssertNil(item.note, "It is old news when More opens again")
    }

    /// macOS may refuse and still note the wish, as after somebody switched Wisp off there once. Then it is in the list already.
    func testARefusalThatOnlyWantsAYesSaysSo() {
        mac.isRefusing = true
        mac.stateAfterRefusal = .needsApproval
        let item = LoginItem(mac.service)
        item.turn(on: true)
        XCTAssertTrue(item.isOn)
        XCTAssertEqual(item.note, "macOS waits for you to allow it.")
    }

    func testItIsUnderMoreAndReadEachTime() async throws {
        let app = try app()
        app.isPanelOpen = true
        let window = panel(app)
        XCTAssertFalse(texts(in: window).contains("Open at login"), "The panel stays short")
        app.isShowingMore = true
        XCTAssertTrue(texts(in: window).contains("Open at login"))
        XCTAssertFalse(app.loginItem.isOn, "Off at first")
        app.isPanelOpen = false
        await app.shutdown()
    }

    /// A test must never add anything to the Mac that it runs on.
    func testTheDefaultIsMadeUp() {
        let item = Senses().loginItem
        item.turn(on: true)
        XCTAssertTrue(item.isOn)
        XCTAssertFalse(Senses().loginItem.isOn, "Each has its own")
    }
}
