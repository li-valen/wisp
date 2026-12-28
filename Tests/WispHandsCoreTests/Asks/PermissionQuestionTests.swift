import CoreGraphics
import XCTest
@testable import WispHandsCore

/// What macOS asks, only the person answers. And what the reader knows about an element whose process is not the app in front.
final class PermissionQuestionTests: XCTestCase {
    /// Notes in front, and something of another process at every place.
    private struct Desk: AccessDesktop {
        let app: FrontApp?
        let window: TreeNode?
        let top: TreeNode?
        var focus: TreeNode?
        var menus: [TreeNode] = []
        var hosts: [TreeNode: String] = [:]
        /// Whose window is on top everywhere.
        var owner: Int32?
        var place = Sight.inFront
        var isMute = false

        func frontApp() -> FrontApp? { app }
        func frontWindow() -> TreeNode? { window }
        func openMenus() -> [TreeNode] { menus }
        func menuBar() -> TreeNode? { nil }
        func focusedNode() -> TreeNode? { focus }
        func node(at point: CGPoint) throws -> TreeNode? { if isMute { throw AccessError.unsupported } else { return top } }
        func sight() -> Sight { place }
        func windowOwners() -> WindowOwners? { owner.map { owner in WindowOwners { _ in owner } } }
        func bundleID(of process: Int32) -> String? { process == 99 ? "com.apple.UserNotificationCenter" : "com.example.other" }
        func host(of node: TreeNode, unless app: Int32?) -> String? { hosts[node] }
        var isTypingProtected: Bool { false }
    }

    private let tree = FakeTree()
    private let screens = [FakeTree.screen]
    private let notes = FrontApp(name: "Notes", bundleID: "com.apple.Notes", window: "Groceries", pid: 7)
    private let pixel = HandTarget.pixel(PicturePixel(x: 20, y: 20))

    private func failure(_ command: HandCommand, _ desk: Desk, asks: Bool = true) async -> HandsFailure? {
        let reader = ElementReader(desktop: desk)
        await reader.judges(asks)
        do { _ = try await reader.aim(command, on: screens) } catch { return error as? HandsFailure }
        return nil
    }

    func testAnAnswerToMacOSIsNeverGiven() async {
        for name in ["Allow", "Don’t Allow", "OK", "Open"] {
            let button = tree.add("AXButton", name)
            for host in ["com.apple.UserNotificationCenter", "com.apple.coreservices.uiagent", "com.apple.CoreLocationAgent", "com.apple.SecurityAgent"] {
                let desk = Desk(app: notes, window: tree.window(), top: button, focus: button, hosts: [button: host])
                for asks in [true, false] {  // also with the switch off
                    for command in [HandCommand.click(pixel), .click(pixel, .double), AskKit.key("return"), AskKit.key("space"), .type(text: "\n")] {
                        let found = await failure(command, desk, asks: asks)
                        XCTAssertEqual(found, .permissionQuestion, "\(name) of \(host), \(command)")
                    }
                    let scroll = await failure(.scroll(.down, at: pixel), desk, asks: asks)
                    XCTAssertNil(scroll, "scrolling answers nothing")
                }
            }
        }
        XCTAssertLessThanOrEqual(HandsFailure.permissionQuestion.note.count, 100, "Claude gets no more of it")
    }

    /// The process that asks may say nothing about its window. Then the button of the app below it is found, or nothing at all, and the click would still
    /// land on the question.
    func testWhoseWindowIsOnTopCountsAsWell() async {
        let join = tree.add("AXButton", "Join"), window = tree.window()
        let desks = [
            Desk(app: notes, window: window, top: join, owner: 99), Desk(app: notes, window: window, top: join, owner: 99, isMute: true),
            Desk(app: notes, window: window, top: join, owner: 99, place: .behind),
        ]
        for (index, desk) in desks.enumerated() {
            for asks in [true, false] {
                for command in [HandCommand.click(pixel), .click(pixel, .right), .drag(from: pixel, to: pixel), .type(text: "a", into: pixel)] {
                    let found = await failure(command, desk, asks: asks)
                    XCTAssertEqual(found, .permissionQuestion, "\(index), \(command)")
                }
                let scroll = await failure(.scroll(.down, at: pixel), desk, asks: asks)
                XCTAssertNil(scroll)
            }
        }
        for owner in [nil, 7, 8] as [Int32?] {
            let found = await failure(.click(pixel), Desk(app: notes, window: window, top: join, owner: owner))
            XCTAssertNil(found)
        }
    }

    /// The same words in a window of an app or on a page are not macOS's.
    func testOtherWindowsAreTouchedAsEver() async {
        for name in ["Allow", "Don’t Allow", "OK"] {
            let button = tree.add("AXButton", name)
            let own = Desk(app: notes, window: tree.window(), top: button)
            let page = Desk(app: notes, window: tree.window(), top: button, hosts: [button: "com.apple.WebKit.WebContent"])
            for desk in [own, page] {
                let found = await failure(.click(pixel), desk)
                XCTAssertNil(found, name)
            }
        }
    }

    func testANotificationMayAskWhetherAnAppMaySendThem() async {
        for (name, isAsking) in [("Allow", true), ("Don’t Allow", true), ("Mail from Anna", false), ("Reply", false), ("Restart", false)] {
            let button = tree.add("AXButton", name)
            let desk = Desk(app: notes, window: tree.window(), top: button, hosts: [button: "com.apple.notificationcenterui"])
            let found = await failure(.click(pixel), desk)
            XCTAssertEqual(found, isAsking ? .permissionQuestion : nil, name)
        }
    }

    func testWhatLiesOverTheAppKeepsItsOwnName() async throws {
        let button = tree.add("AXButton", "Restart")
        let desk = Desk(app: notes, window: tree.window(), top: button, hosts: [button: "com.apple.loginwindow"])
        let aim = try await ElementReader(desktop: desk).aim(.click(pixel), on: screens)
        XCTAssertEqual(aim.context.extras.host, "com.apple.loginwindow")
        XCTAssertEqual(aim.context.app, notes)
    }

    // MARK: - The Apple menu

    func testAnItemOfTheAppleMenuIsKnownByItsMenu() async throws {
        for (title, isApple) in [("Apple", true), ("Server", false)] {
            let bar = tree.add("AXMenuBar"), holder = tree.add("AXMenuBarItem", title, in: bar), menu = tree.add("AXMenu", in: holder)
            let restart = tree.add("AXMenuItem", "Restart…", in: menu)
            let desk = Desk(app: notes, window: tree.window(), top: restart)
            let aim = try await ElementReader(desktop: desk).aim(.click(pixel), on: screens)
            XCTAssertEqual(aim.context.extras.isInAppleMenu, isApple, title)
        }
    }

    /// Only for these items, or every click on a menu would cost two more trips to the app.
    func testOtherItemsAreNotFollowedToTheirMenu() async throws {
        let bar = tree.add("AXMenuBar"), holder = tree.add("AXMenuBarItem", "Apple", in: bar), menu = tree.add("AXMenu", in: holder)
        for name in ["Copy", "Sleep"] {
            let item = tree.add("AXMenuItem", name, in: menu)
            _ = try await ElementReader(desktop: Desk(app: notes, window: tree.window(), top: item)).aim(.click(pixel), on: screens)
            XCTAssertFalse(tree.wasAsked(holder), name)
        }
    }
}
