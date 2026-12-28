import CoreGraphics
import WispHandsCore
import XCTest
@testable import WispHands

/// Whole tasks while the person goes on with something else: which app and window the list and the steps are about.
@MainActor
final class WholeTaskWorkplaceTests: XCTestCase {
    private let area = CGRect(x: 100, y: 100, width: 800, height: 600)
    private let button = CGRect(x: 100, y: 20, width: 120, height: 24)

    /// Mail with a button, Pages with a letter, and Safari with a page. Mail is in front.
    private struct Desk {
        let mac = FakeMac()
        let mail, open, pages, letter, safari: MacNode

        init(_ area: CGRect, _ button: CGRect) {
            mail = mac.addApp("Mail", "com.apple.mail", window: "Inbox")
            open = mac.add("AXButton", "Open", at: button, in: mail)
            pages = mac.addApp("Pages", "com.apple.iWork.Pages", window: "Letter")
            letter = mac.add("AXTextArea", "Letter", at: area, in: pages)
            mac.putFocus(on: letter)
            safari = mac.addApp("Safari", "com.apple.Safari", window: "News")
            mac.add("AXLink", "Weather", at: button, in: safari)
        }

        /// What the button sets off, right away or after a while.
        func opens(after seconds: Double = 0, _ act: @escaping FakeMac.Action) {
            mac.change(open) {
                $0.act = { mac in
                    if seconds == 0 { return act(mac) }
                    DispatchQueue.global().asyncAfter(deadline: .now() + seconds) { act(mac) }
                }
            }
        }
    }

    private func desk() -> Desk { Desk(area, button) }

    private static func app(in message: String) -> String {
        message.split(separator: "\n").first { $0.hasPrefix("App: ") }.map { String($0.dropFirst(5)) } ?? "none"
    }

    // MARK: - One app and window

    func testTheListAndTheStepsAreAboutTheSameAppWhateverComesToTheFront() async throws {
        let desk = desk(), mac = desk.mac
        let kit = WholeTaskKit(mac, model: ScriptedModel { turn, message, write in
            guard turn < 3 else { return write("It is open.") }
            mac.personGoes(to: turn == 1 ? "Pages" : "Safari")
            write("@do click \(message.id(of: "button \"Open\""))\n")
        })
        let opened = CallNotes()
        desk.opens { _ in opened.all.append("opened") }
        let outcome = try await kit.run("Open it")
        XCTAssertEqual(outcome, .answered)
        XCTAssertEqual(kit.model.messages.map(Self.app), Array(repeating: "Mail, window \"Inbox\"", count: 3))
        XCTAssertEqual(opened.all.count, 2, "a press reaches it from everywhere")
        XCTAssertEqual(mac.frontName, "Safari")
        XCTAssertEqual(mac.gaveBack, [])
        XCTAssertNil(mac.place, "it ends with the task")
    }

    func testAnAppThatQuitIsNotReplacedByThePersonsApp() async throws {
        let desk = desk(), mac = desk.mac
        let kit = WholeTaskKit(mac, model: ScriptedModel { turn, message, write in
            guard turn == 1 else { return write("Mail is closed.") }
            mac.quit("Mail", front: "Pages")
            write("@do click \(message.id(of: "button \"Open\""))\n@do type \"Hello\"\n")
        })
        _ = try await kit.run("Open it")
        XCTAssertEqual(Self.app(in: kit.model.messages[1]), "Mail")
        XCTAssertFalse(kit.model.messages[1].contains("Letter"), kit.model.messages[1])
        XCTAssertTrue(kit.model.messages[1].hasPrefix("Steps: 1 failed (your window was closed"), kit.model.messages[1])
        XCTAssertEqual(mac.value(desk.letter), "")
    }

    /// The person asks something else, and the task before still lets go of a key.
    func testPeekReadsTheFrontAppWhileATaskEnds() async throws {
        let desk = desk(), reader = ElementReader(desktop: desk.mac)
        let list = try await reader.preview(isNew: true)
        await reader.adopt(list)
        await reader.work(in: list.app)
        desk.mac.personGoes(to: "Pages")
        let again = try await reader.preview(isNew: false)
        XCTAssertEqual(again.app?.name, "Mail")
        let peek = try await reader.preview(isNew: true)
        XCTAssertEqual(peek.app?.name, "Pages")
        XCTAssertEqual(peek.elements.map(\.name), ["Letter"])
        let place = await reader.workplace()
        XCTAssertEqual(place?.name, "Mail", "a task that still runs keeps its window")
    }

    /// The person begins to ask something while a task goes on.
    func testAQuestionThatMayNeverBeAskedLeavesTheTaskWhereItIs() async throws {
        let desk = desk(), mac = desk.mac, opened = CallNotes()
        desk.opens { _ in opened.all.append("opened") }
        let loop = LoopBox()
        let kit = WholeTaskKit(mac, model: ScriptedModel { turn, message, write in
            guard turn < 3 else { return write("It is open.") }
            mac.personGoes(to: "Pages")
            await loop.peek()
            write("@do click \(message.id(of: "button \"Open\""))\n")
        })
        loop.loop = kit.loop
        _ = try await kit.run("Open it")
        XCTAssertEqual(kit.model.messages.map(Self.app), Array(repeating: "Mail, window \"Inbox\"", count: 3))
        XCTAssertEqual(opened.all.count, 2)
    }

    @MainActor
    private final class LoopBox {
        var loop: HandsLoop?
        /// Reads what is in front, for a question.
        func peek() async { await loop?.peek().isRead(within: .seconds(5)) }
    }

    /// Somebody who types elsewhere would otherwise keep every step waiting for its full time.
    func testTheSettlerHearsTheTasksApp() async throws {
        let desk = desk(), mac = desk.mac
        desk.opens { _ in }
        let kit = WholeTaskKit(mac, model: ScriptedModel { _, message, write in
            mac.personGoes(to: "Pages")
            let click = "@do click \(message.id(of: "button \"Open\""))\n"
            write(String(repeating: click, count: 4) + "@do done \"Open.\"\n")
        })
        let typing = Task { [mac] in
            while !Task.isCancelled {
                mac.personTypes("x")
                do { try await Task.sleep(for: .milliseconds(5)) } catch { return }
            }
        }
        defer { typing.cancel() }
        let start = ContinuousClock.now
        let outcome = try await kit.run("Open it")
        XCTAssertEqual(outcome, .done("Open."))
        XCTAssertLessThan(start.duration(to: .now), .milliseconds(1_500), "four steps would take 600 ms each")
    }

    /// Slack and VS Code turn into screen reader mode once they are asked. That must not happen to somebody who works in one.
    func testNoPageIsAskedForInThePersonsApp() async throws {
        let desk = desk(), mac = desk.mac
        desk.opens { _ in }
        let kit = WholeTaskKit(mac, model: ScriptedModel { turn, message, write in
            guard turn == 1 else { return write("Done.") }
            mac.personGoes(to: "Pages")
            write("@do click \(message.id(of: "button \"Open\""))\n")
        })
        _ = try await kit.run("Open it")
        XCTAssertFalse(mac.shownPages.isEmpty)
        XCTAssertEqual(Set(mac.shownPages), ["Mail"])
    }

    // MARK: - Another app comes up

    func testALinkThatOpensAnotherAppMovesTheTaskThere() async throws {
        for late in [0, 0.9] {
            let desk = desk(), mac = desk.mac
            desk.opens(after: late) { $0.switchTo("Safari") }
            let kit = WholeTaskKit(mac, model: ScriptedModel { turn, message, write in
                guard turn == 1 else { return write("There it is.") }
                write("@do click \(message.id(of: "button \"Open\""))\n")
                // Claude is still writing.
                try await Task.sleep(for: .seconds(late * 1.3))
            })
            _ = try await kit.run("Open the link")
            XCTAssertEqual(Self.app(in: kit.model.messages[1]), "Safari, window \"News\"", "after \(late) s")
            XCTAssertEqual(mac.frontName, "Safari")
            XCTAssertEqual(mac.gaveBack, [], "they were watching")
        }
    }

    func testTheFrontGoesBackToSomebodyWhoIsTyping() async throws {
        let desk = desk(), mac = desk.mac
        desk.opens(after: 0.05) { $0.switchTo("Safari") }
        let kit = WholeTaskKit(mac, model: ScriptedModel { turn, message, write in
            guard turn == 1 else { return write("There it is.") }
            mac.personGoes(to: "Pages")
            // Or that could be what brings the next app up.
            try await Task.sleep(for: HandsTiming.before)
            mac.personTypes("Dear Ann")
            write("@do click \(message.id(of: "button \"Open\""))\n")
        })
        _ = try await kit.run("Open the link")
        XCTAssertEqual(Self.app(in: kit.model.messages[1]), "Safari, window \"News\"", "the task goes on there")
        XCTAssertEqual(mac.gaveBack, ["Pages"])
        XCTAssertEqual(mac.frontName, "Pages")
        mac.personTypes(",")
        XCTAssertEqual(mac.value(desk.letter), "Dear Ann,")
    }

    func testAnAppThatThePersonOpenedIsLeftAlone() async throws {
        let desk = desk(), mac = desk.mac
        desk.opens { _ in }
        let kit = WholeTaskKit(mac, model: ScriptedModel { turn, message, write in
            guard turn == 1 else { return write("It is open.") }
            write("@do click \(message.id(of: "button \"Open\""))\n")
        })
        kit.stage.onApproach = { aim in if aim.point != nil { mac.personGoes(to: "Pages") } }
        _ = try await kit.run("Open it")
        XCTAssertEqual(Self.app(in: kit.model.messages[1]), "Mail, window \"Inbox\"")
        XCTAssertEqual([mac.frontName ?? "", "\(mac.gaveBack)"], ["Pages", "[]"])
        XCTAssertEqual(mac.value(desk.letter), "")
    }

    /// cmd+tab says nothing about whether the app of the task has reacted.
    func testTheirSwitchIsNoReaction() async throws {
        let before = FrontAppEvents(desktop: MacDesktop(), person: person(changedApps: .seconds(5))).last
        FrontAppEvents(desktop: MacDesktop(), person: person(changedApps: .milliseconds(100))).appChanged()
        XCTAssertEqual(FrontAppEvents(desktop: MacDesktop(), person: .away).last, before)
        FrontAppEvents(desktop: MacDesktop(), person: person(changedApps: .seconds(5))).appChanged()
        XCTAssertNotEqual(FrontAppEvents(desktop: MacDesktop(), person: .away).last, before, "a link has brought it up")
    }

    private func person(changedApps ago: Duration) -> Person {
        Person(quiet: { ago }, sinceInput: { ago }, sinceScroll: { ago }, sinceSwitch: { ago }, clipboard: { 0 })
    }

    // MARK: - Another window of the same app

    func testADialogOfTheAppIsTheNewWindow() async throws {
        let desk = desk(), mac = desk.mac, button = button
        desk.opens { mac in
            let dialog = mac.openWindow("Account", in: "Mail", at: CGRect(x: 300, y: 200, width: 400, height: 300))
            mac.add("AXButton", "Continue", at: button.offsetBy(dx: 300, dy: 250), in: dialog)
        }
        let kit = WholeTaskKit(mac, model: ScriptedModel { turn, message, write in
            guard turn == 1 else { return write("A dialog.") }
            mac.personGoes(to: "Pages")
            write("@do click \(message.id(of: "button \"Open\""))\n")
        })
        _ = try await kit.run("Open it")
        XCTAssertEqual(Self.app(in: kit.model.messages[1]), "Mail, window \"Account\"")
        XCTAssertEqual(kit.model.messages[1].id(of: "button \"Continue\""), "e2")
        XCTAssertEqual(mac.frontName, "Pages")
    }

    /// The app names the window that they use, and that has not come from the step.
    func testAStepBehindAnotherWindowOfTheAppLeavesTheTaskWhereItIs() async throws {
        let desk = desk(), mac = desk.mac, opened = CallNotes()
        let other = mac.openWindow("Re: Rent", in: "Mail")
        mac.personClicks(desk.mail)
        desk.opens { _ in opened.all.append("opened") }
        for theirs in ["Mail", "Pages"] {
            mac.personClicks(desk.mail)
            mac.personRests()
            let kit = WholeTaskKit(mac, model: ScriptedModel { turn, message, write in
                guard turn < 3 else { return write("It is open.") }
                if turn == 1 {
                    mac.personClicks(other)
                    mac.personGoes(to: theirs)
                    mac.personRests()
                }
                write("@do click \(message.id(of: "button \"Open\""))\n")
            })
            _ = try await kit.run("Open it")
            XCTAssertEqual(kit.model.messages.map(Self.app), Array(repeating: "Mail, window \"Inbox\"", count: 3), theirs)
            XCTAssertEqual(mac.apps["Mail"]?.window, other.id)
        }
        XCTAssertEqual(opened.all.count, 4)
    }

    /// It is there long after the screen seemed quiet. The next step still goes to it, as it does where only the app in front counts.
    func testANewWindowThatComesLateGetsTheNextStep() async throws {
        let mac = FakeMac(), area = area
        let notes = mac.addApp("Notes", "com.apple.Notes", window: "All Notes", shortcuts: [
            KeyChord(.character("n"), .command): { mac in
                DispatchQueue.global().asyncAfter(deadline: .now() + 0.25) {
                    let window = mac.openWindow("New Note", in: "Notes")
                    mac.putFocus(on: mac.add("AXTextArea", "Note", at: area, in: window))
                }
            },
        ])
        let list = mac.add("AXTextArea", "Search", at: area, in: notes)
        mac.putFocus(on: list)
        let kit = WholeTaskKit(mac, model: ScriptedModel { _, _, write in
            write("@do key cmd+n\n")
            try await Task.sleep(for: .milliseconds(500))
            write("@do type \"Milk\"\n@do done \"Written.\"\n")
        })
        let outcome = try await kit.run("A new note")
        XCTAssertEqual(outcome, .done("Written."))
        XCTAssertEqual(mac.value(list), "")
        XCTAssertEqual(mac.focus(of: "Notes").map { mac.value(MacNode(mac: mac, id: $0)) }, "Milk")
    }

    /// They look something up in another mail while Claude writes.
    func testAWindowTheyUsedInBetweenIsNotTaken() async throws {
        let desk = desk(), mac = desk.mac
        let other = mac.openWindow("Re: Rent", in: "Mail")
        mac.personClicks(desk.mail)
        mac.personRests()
        desk.opens { _ in }
        let kit = WholeTaskKit(mac, model: ScriptedModel { turn, message, write in
            guard turn == 1 else { return write("It is open.") }
            write("@do click \(message.id(of: "button \"Open\""))\n")
            try await Task.sleep(for: .milliseconds(300))
            mac.personClicks(other)
        })
        _ = try await kit.run("Open it")
        XCTAssertEqual(Self.app(in: kit.model.messages[1]), "Mail, window \"Inbox\"")
    }

    func testAClosedWindowIsNotReplacedByTheNextOne() async throws {
        let desk = desk(), mac = desk.mac
        let other = mac.openWindow("Re: Rent", in: "Mail")
        let field = mac.add("AXTextArea", "Message", at: area, in: other)
        mac.personClicks(desk.mail)
        mac.personRests()
        let kit = WholeTaskKit(mac, model: ScriptedModel { turn, _, write in
            guard turn == 1 else { return write("You closed it.") }
            mac.personPresses(KeyChord(.character("w"), .command))
            mac.closeWindow(desk.mail)
            mac.putFocus(on: field)
            write("@do type \"Hello\"\n")
        })
        _ = try await kit.run("Write hello")
        XCTAssertTrue(kit.model.messages[1].hasPrefix("Steps: 1 failed (your window was closed"), kit.model.messages[1])
        XCTAssertEqual(Self.app(in: kit.model.messages[1]), "Mail")
        XCTAssertEqual(mac.value(field), "")
    }

    /// The person has swiped to another desktop right after asking. The app names no window there, but the one of the question is known.
    func testTheWindowOfTheQuestionIsFoundOnAnotherDesktop() async throws {
        let desk = desk(), mac = desk.mac
        let opened = CallNotes()
        desk.opens { _ in opened.all.append("opened") }
        let kit = WholeTaskKit(mac, model: ScriptedModel { turn, message, write in
            guard turn == 1 else { return write("It is open.") }
            mac.moveToAnotherDesktop(desk.mail)
            mac.personGoes(to: "Pages")
            write("@do click \(message.id(of: "button \"Open\""))\n")
        })
        _ = try await kit.run("Open it")
        XCTAssertEqual(opened.all, ["opened"])
        XCTAssertEqual(kit.model.messages[1].id(of: "button \"Open\""), "e1", "and it can still be read")
    }
}
