import CoreGraphics
import WispHandsCore
import XCTest
@testable import WispHands

/// The hands of a task rest while the person talks to Wisp, and they go on afterwards, also if something small was done for them in between.
@MainActor
final class WholeTaskRestTests: XCTestCase {
    private let area = CGRect(x: 100, y: 100, width: 800, height: 600)
    private var mac = FakeMac()
    private let pressed = CallNotes(), saved = CallNotes()
    private let save = KeyChord(.character("s"), .command)
    private let words = (1...300).map { "word \($0)" }.joined(separator: ", ")

    private struct Desk { let note, letter: MacNode }

    /// Notes in front with a note and two buttons, and Pages behind it.
    private func desk() -> Desk {
        let notes = mac.addApp("Notes", "com.apple.Notes", window: "Groceries")
        for (index, name) in ["Share", "Lock"].enumerated() {
            mac.add("AXButton", name, at: CGRect(x: 100 + index * 200, y: 20, width: 100, height: 24), in: notes) { [pressed] in $0.act = { _ in pressed.all.append(name) } }
        }
        let note = mac.add("AXTextArea", "Note", at: area, in: notes)
        let letter = mac.add("AXTextArea", "Letter", at: area, in: mac.addApp("Pages", "com.apple.iWork.Pages", window: "Letter", shortcuts: [save: { [saved] _ in saved.all.append("saved") }]))
        [note, letter].forEach(mac.putFocus)
        mac.bringUp(notes.id)
        return Desk(note: note, letter: letter)
    }

    private func quiet(_ time: Int) async throws { try await Task.sleep(for: .milliseconds(time)) }

    // MARK: - Resting

    /// In front and behind. Not one letter more goes out, and later the rest of it does.
    func testATextWaitsInTheMiddleAndGoesOn() async throws {
        for isBehind in [false, true] {
            mac = FakeMac()
            let desk = desk(), mac = mac
            let kit = WholeTaskKit(mac, model: ScriptedModel { [words] _, _, write in
                if isBehind { mac.personGoes(to: "Pages") }
                write("@do type \"\(words)\"\n@do done \"There.\"\n")
            })
            let running = Task { try await kit.run("Write it down") }
            await kit.waitUntil("it types") { mac.value(desk.note).count > 200 }
            kit.tools.rest.isOn = true
            try await kit.tools.rest.isAtRest()
            let before = mac.value(desk.note).count
            XCTAssertLessThan(before, words.count, "behind \(isBehind)")
            try await quiet(300)
            XCTAssertEqual(mac.value(desk.note).count, before, "behind \(isBehind)")
            kit.tools.rest.isOn = false
            let outcome = try await running.value
            XCTAssertEqual(outcome, .done("There."))
            XCTAssertEqual(mac.value(desk.note), words)
            XCTAssertEqual(kit.model.messages.count, 1, "Claude hears nothing of it")
        }
    }

    func testNoStepBeginsAndTheTimeStandsStill() async throws {
        _ = desk()
        let mac = mac, kit = WholeTaskKit(mac, limits: HandsLimits(time: .milliseconds(900)), model: ScriptedModel { _, message, write in
            write("@do click \(message.id(of: "button \"Share\""))\n@do wait 0.1\n@do click \(message.id(of: "button \"Lock\""))\n@do done \"There.\"\n")
        })
        let running = Task { try await kit.run("Share it") }
        await kit.waitUntil("the first was pressed") { pressed.all == ["Share"] }
        kit.tools.rest.isOn = true
        try await quiet(1_200)
        XCTAssertEqual(pressed.all, ["Share"])
        kit.tools.rest.isOn = false
        let outcome = try await running.value
        XCTAssertEqual(outcome, .done("There."))
        XCTAssertEqual(pressed.all, ["Share", "Lock"])
        withExtendedLifetime(mac) {}
    }

    /// Esc twice, in the middle of a text and between two steps.
    func testAStopEndsATaskThatRestsAtOnce() async throws {
        for step in ["@do type \"\(words)\"\n", "@do wait 0.3\n@do key a\n"] {
            mac = FakeMac()
            let desk = desk(), mac = mac
            let kit = WholeTaskKit(mac, model: ScriptedModel { _, _, write in write(step + "@do done \"There.\"\n") })
            let running = Task { try await kit.run("Do it") }
            await kit.waitUntil("it is under way") { kit.watcher.onStop != nil && (mac.value(desk.note).count > 100 || step.contains("wait")) }
            kit.tools.rest.isOn = true
            try await quiet(400)
            let (begin, before) = (ContinuousClock.now, mac.value(desk.note).count)
            kit.watcher.onStop?(.escape)
            let outcome = try await running.value
            XCTAssertEqual(outcome, .stopped(.escape))
            XCTAssertLessThan(begin.duration(to: .now), .milliseconds(200))
            XCTAssertEqual(mac.value(desk.note).count, before)
        }
    }

    /// The keys go down when it is aimed at already, and they write something in the window meanwhile.
    func testAStepThatWasAimedAtIsAimedAtAnew() async throws {
        let desk = desk(), mac = mac
        let kit = WholeTaskKit(mac, model: ScriptedModel { turn, message, write in
            guard turn == 1 else { return write("There.") }
            write("@do click \(message.id(of: "button \"Share\""))\n@do done \"There.\"\n")
        })
        let rest = kit.tools.rest
        kit.stage.onApproach = { _ in
            rest.isOn = true
            DispatchQueue.global().asyncAfter(deadline: .now() + 0.2) {
                mac.personTypes("Eggs")
                rest.isOn = false
            }
        }
        _ = try await kit.run("Share it")
        XCTAssertEqual(pressed.all, [], "Claude has not seen the eggs")
        XCTAssertEqual(kit.model.messages.count, 2)
        XCTAssertEqual(mac.value(desk.note), "Eggs")
    }

    // MARK: - Something small in between

    /// "Press command S" in Pages, while Wisp writes a note behind it.
    func testAKeyInAnotherAppLeavesTheTaskWhereItWas() async throws {
        let desk = desk(), mac = mac
        let kit = WholeTaskKit(mac, model: ScriptedModel { [saved] _, message, write in
            mac.personGoes(to: "Pages")
            write("@do type \"Milk\"\n")
            while saved.all.isEmpty { try await Task.sleep(for: .milliseconds(5)) }
            write("@do type \" and eggs\"\n@do click \(message.id(of: "button \"Share\""))\n@do done \"There.\"\n")
        })
        let running = Task { try await kit.run("Add milk and eggs") }
        await kit.waitUntil("it has begun") { mac.value(desk.note) == "Milk" }
        let end = try await kit.says(.key(save), countsAs: .shortcut)
        XCTAssertEqual(end, .done(""))
        XCTAssertEqual(saved.all, ["saved"])
        XCTAssertNotNil(kit.watcher.onStop, "Esc still stops the task")
        let outcome = try await running.value
        XCTAssertEqual(outcome, .done("There."))
        XCTAssertEqual([mac.value(desk.note), mac.value(desk.letter)], ["Milk and eggs", ""])
        XCTAssertEqual(pressed.all, ["Share"])
        XCTAssertEqual([mac.frontName, "\(kit.model.messages.count)"], ["Pages", "1"])
    }

    /// "Copy your answer" in the middle of one. What the task has copied is gone, and it must not paste that for it.
    func testWhatWasCopiedForThemIsTheirs() async throws {
        let paste = KeyChord(.character("v"), .command), pasted = CallNotes(), mac = mac
        let notes = mac.addApp("Notes", "com.apple.Notes", window: "Groceries", shortcuts: [paste: { _ in pasted.all.append("pasted") }])
        mac.putFocus(on: mac.add("AXTextArea", "Note", at: area, in: notes))
        let kit = WholeTaskKit(mac, model: ScriptedModel { turn, _, write in
            guard turn == 1 else { return write("Hm.") }
            write("@do key cmd+c\n")
            while mac.copies < 2 { try await Task.sleep(for: .milliseconds(5)) }
            write("@do key cmd+v\n")
        })
        let running = Task { try await kit.run("Copy it into the note") }
        await kit.waitUntil("it has copied") { mac.copies == 1 }
        try await quiet(200)
        mac.lock.withLock { mac.copies += 1 }
        kit.tools.didForThem(.copy)
        _ = try await running.value
        XCTAssertEqual(pasted.all, [])
        XCTAssertTrue(kit.model.messages[1].hasPrefix("Steps: 1 done, 2 failed (the clipboard is theirs"), kit.model.messages[1])
    }

    /// The very window of the task. That is as if they had scrolled there themselves, so Claude looks again before it goes on.
    func testAScrollInTheWindowOfTheTaskMeansANewLook() async throws {
        let desk = desk(), mac = mac
        let kit = WholeTaskKit(mac, model: ScriptedModel { turn, message, write in
            if turn == 1 { return write("@do type \"Milk\"\n@do wait 0.8\n@do click \(message.id(of: "button \"Share\""))\n@do done \"There.\"\n") }
            write("@do click \(message.id(of: "button \"Lock\""))\n@do done \"There.\"\n")
        })
        let running = Task { try await kit.run("Add milk and share it") }
        await kit.waitUntil("it has begun") { mac.value(desk.note) == "Milk" }
        _ = try await kit.says(.scroll(.down, steps: 5), countsAs: .scroll)
        let outcome = try await running.value
        XCTAssertEqual(outcome, .done("There."))
        XCTAssertEqual(pressed.all, ["Lock"], "What was written for the old picture is not done")
        XCTAssertEqual(kit.model.messages.count, 2)
    }
}
