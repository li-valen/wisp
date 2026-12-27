import CoreGraphics
import XCTest
@testable import WispHandsCore

/// The person goes on with their own work while Claude writes. What is meant for one app, tab or chat must not land in another.
@MainActor
final class HandsFrontTests: XCTestCase {
    private static let frame = CGRect(x: 0, y: 0, width: 800, height: 600)
    private let mail = FrontApp(name: "Mail", bundleID: "com.apple.mail", window: "Inbox", frame: frame)
    private let shell = FrontApp(name: "Terminal", bundleID: "com.apple.Terminal", window: "zsh", frame: frame)

    private func slack(_ channel: String, unread: Int = 0) -> FrontApp {
        FrontApp(name: "Slack", bundleID: "com.tinyspeck.slackmacgap", window: "\(channel) (\(unread)) - Slack", frame: Self.frame)
    }

    /// The apps in front, which can change at any moment. An element always belongs to the app that was listed.
    private final class Desk: ElementListing, @unchecked Sendable {
        private let lock = NSLock()
        private let listed: FrontApp
        private var front: FrontApp
        private var element: ActionContext?
        private var fields = 0

        init(_ listed: FrontApp) { (self.listed, front) = (listed, listed) }

        func bring(_ app: FrontApp) { lock.withLock { (front, fields) = (app, fields + 1) } }
        func begin() {}
        func read() -> ElementList { ElementList(app: listed, elements: []) }
        func inFront() -> FrontApp? { lock.withLock { front } }

        func aim(_ command: HandCommand, on screens: [ScreenFrame]) -> Aim {
            lock.withLock {
                if case .click(.element, _) = command {
                    return Aim(point: CGPoint(x: 5, y: 5), context: ActionContext(app: listed, kind: .button, name: "Reply"))
                }
                var context = ActionContext(app: front, kind: .area, name: "Message to the team")
                context.focus = FocusMark(fields)
                return Aim(point: command.hasPixel ? CGPoint(x: 5, y: 5) : nil, context: context)
            }
        }
    }

    private func statuses(
        _ steps: String, on desk: Desk, stage: (any HandsStage)? = nil, before: @escaping @Sendable () -> Void = {},
        doing: @escaping @Sendable (HandCommand) -> Void = { _ in }
    ) async throws -> [StepResult.Status] {
        let kit = LoopKit()
        let brain = StreamingBrain(log: kit.log) { turn, write in
            guard turn.number == 1 else { return write("I see.") }
            before()
            write(steps)
        }
        let hands = ScriptedHands(log: kit.log) { command, _, _ in doing(command) }
        _ = try await kit.loop(brain, listing: desk, hands: hands, stage: stage).run()
        return brain.turns.last?.results.map(\.status) ?? []
    }

    // MARK: - Another app

    /// "Reply that I'm coming": the button in Mail can be pressed behind the terminal, and the text must not run there.
    func testTextAfterAPressBehindAnotherAppGoesNowhere() async throws {
        let (desk, shell) = (Desk(mail), shell)
        let steps = "@do click e1\n@do type \"Hi Anna,\\nI'm coming.\\n\"\n"
        let result = try await statuses(steps, on: desk, before: { desk.bring(shell) })
        XCTAssertEqual(result, [.ok, .failed(.gone)])
        let undisturbed = try await statuses(steps, on: Desk(mail))
        XCTAssertEqual(undisturbed, [.ok, .ok])
    }

    /// Some apps come forward when one of their buttons is pressed.
    func testAPressThatBringsItsAppForwardGoesOnThere() async throws {
        let (desk, shell, mail) = (Desk(mail), shell, mail)
        let result = try await statuses("@do click e1\n@do key cmd+n\n", on: desk, before: { desk.bring(shell) }, doing: { command in
            if case .click = command { desk.bring(mail) }
        })
        XCTAssertEqual(result, [.ok, .ok])
    }

    /// Ten seconds are long. Whoever has come up meanwhile, Claude looks first.
    func testWhatComesUpDuringAWaitIsLookedAtFirst() async throws {
        let (desk, shell) = (Desk(mail), shell)
        let stage = ScriptedStage()
        var approaches = 0
        stage.onApproach = { _ in
            approaches += 1
            if approaches == 2 { desk.bring(shell) }
        }
        let result = try await statuses("@do click e1\n@do wait 0\n@do type \"rm\"\n", on: desk, stage: stage)
        XCTAssertEqual(result, [.ok, .ok, .notRun])
    }

    // MARK: - Another chat of the same app

    func testTextDoesNotGoToAnotherChat() async throws {
        let (desk, other) = (Desk(slack("general")), slack("random"))
        let steps = "@do type \"I can make it\"\n"
        let switched = try await statuses(steps, on: desk, before: { desk.bring(other) })
        XCTAssertEqual(switched, [.failed(.gone)])
        let (busy, unread) = (Desk(slack("general")), slack("general", unread: 3))
        let same = try await statuses(steps, on: busy, before: { busy.bring(unread) })
        XCTAssertEqual(same, [.ok], "only a mail came")
    }

    /// What Wisp does itself may well change the title.
    func testATitleThatAStepHasChangedIsNoReasonToStop() async throws {
        let (desk, other) = (Desk(slack("general")), slack("random"))
        let result = try await statuses("@do type \"/join random\"\n@do key down\n", on: desk, doing: { command in
            if case .type = command { desk.bring(other) }
        })
        XCTAssertEqual(result, [.ok, .ok])
    }

    func testAYesIsNotForAnotherChat() async throws {
        for (other, expected) in [(slack("random"), StepResult.Status.failed(.gone)), (slack("general", unread: 1), .failed(.gone))] {
            let desk = Desk(slack("general"))
            let stage = ScriptedStage()
            var asked: [String] = []
            stage.onConfirm = { question in
                asked.append(question.text)
                desk.bring(other)  // the draft there has a field of its own
                return true
            }
            let result = try await statuses("@do key return\n", on: desk, stage: stage)
            XCTAssertEqual(result, [expected], other.window)
            XCTAssertEqual(asked, ["“Return” in Slack (general (0) - Slack) sends this. Go ahead?"], "it says where")
        }
    }

    /// "Messenger" and "Anna messaged you", in turns. A task must not end because of that.
    func testATitleThatBlinksCostsOneLookAndNotTheTask() async throws {
        let (kit, desk) = (LoopKit(), Desk(slack("general")))
        let others = [slack("new message"), slack("general"), slack("new message")]
        let brain = StreamingBrain(log: kit.log) { turn, write in
            guard turn.number <= 3 else { return write("I see.") }
            desk.bring(others[turn.number - 1])
            write("@do type \"Hello\"\n" + (turn.number == 3 ? "@do done \"Written.\"\n" : ""))
        }
        _ = try await kit.loop(brain, listing: desk).run()
        XCTAssertEqual(brain.turns.dropFirst().map { $0.results.map(\.status) }, [[.failed(.gone)], [.ok]])
        XCTAssertEqual(kit.performed.count, 2)
    }

    // MARK: - Pixels

    /// Both pixels are from the same picture. The first click has opened a dialog, and the second place is another button there.
    func testAPixelIsNotClickedInAWindowThatHasJustOpened() async throws {
        let mail = mail
        let dialog = FrontApp(name: "Mail", bundleID: "com.apple.mail", window: "Inbox", frame: CGRect(x: 200, y: 200, width: 300, height: 200))
        let desk = Desk(mail)
        let steps = "@do click 20 30\n@do click 640 312\n"
        let result = try await statuses(steps, on: desk, doing: { _ in desk.bring(dialog) })
        XCTAssertEqual(result, [.ok, .failed(.gone)])
        let quiet = try await statuses(steps, on: Desk(mail))
        XCTAssertEqual(quiet, [.ok, .ok])
        let keys = Desk(mail)
        let key = try await statuses("@do click 20 30\n@do key escape\n", on: keys, doing: { _ in keys.bring(dialog) })
        XCTAssertEqual(key, [.ok, .ok], "a key goes to the dialog, as it should")
    }

    /// The picture of the second turn is of screen 2 alone, and Claude leaves out "s2".
    func testAPixelOnAScreenWithoutAPictureIsRefused() async throws {
        let kit = LoopKit()
        let maps = FrontApp(name: "Maps", bundleID: "com.apple.Maps", frame: CGRect(x: 1700, y: 100, width: 800, height: 600))
        let listing = FakeListing(log: kit.log, list: ElementList(app: maps, elements: []), context: ActionContext(app: maps))
        let brain = ScriptedBrain(["@do scroll down\n", "@do click 640 312\n", "@do click 640 312 s2\n@do done \"There.\"\n"])
        let outcome = try await kit.loop(brain, pictures: TwoScreens(log: kit.log), listing: listing).run("Look", pictures: TwoScreens.all())
        XCTAssertEqual(outcome, .done("There."))
        let turns = await brain.turns
        XCTAssertEqual(turns.map { $0.look.pictures.map(\.screen.number) }, [[1, 2], [2], [2]])
        XCTAssertEqual(turns.last?.results.map(\.status), [.failed(.noPicture)])
        XCTAssertEqual(kit.performed.count, 2)
    }
}
