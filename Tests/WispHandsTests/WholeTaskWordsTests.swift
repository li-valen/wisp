import CoreGraphics
import WispHandsCore
import XCTest
@testable import WispHands

/// They say something to a running task, on a made-up Mac: where it types, what it has done by then, and what Claude gets to read.
@MainActor
final class WholeTaskWordsTests: XCTestCase {
    private let area = CGRect(x: 100, y: 100, width: 800, height: 600)
    private var mac = FakeMac()
    private let pressed = CallNotes()
    private let words = (1...300).map { "word \($0)" }.joined(separator: ", ")

    private func notes() -> MacNode {
        let notes = mac.addApp("Notes", "com.apple.Notes", window: "Groceries")
        for (index, name) in ["Monday", "Tuesday"].enumerated() {
            mac.add("AXButton", name, at: CGRect(x: 100 + index * 200, y: 20, width: 100, height: 24), in: notes) { [pressed] in $0.act = { _ in pressed.all.append(name) } }
        }
        let note = mac.add("AXTextArea", "Note", at: area, in: notes)
        mac.putFocus(on: note)
        return note
    }

    /// As the app does it: the hands rest while they talk, and go on once the words are with the task.
    private func say(_ words: String, to kit: WholeTaskKit) async throws {
        kit.tools.rest.isOn = true
        try await Task.sleep(for: .milliseconds(100))
        XCTAssertTrue(kit.loop.hear(TheirWords(words), HandsSettings()))
        kit.tools.rest.isOn = false
    }

    func testTheOtherOneIsPressed() async throws {
        _ = notes()
        let kit = WholeTaskKit(mac, model: ScriptedModel { turn, message, write in
            if turn == 1 { return write("Sure.\n@do click \(message.id(of: "button \"Monday\""))\n@do wait 9\n@do key return\n@do done \"Monday it is.\"\n") }
            write("@do click \(message.id(of: "button \"Tuesday\""))\n@do done \"Tuesday it is.\"\n")
        })
        let running = Task { try await kit.run("Take Monday") }
        await kit.waitUntil("the first one was pressed") { pressed.all == ["Monday"] }
        try await say("No, the other one.", to: kit)
        let outcome = try await running.value
        XCTAssertEqual(outcome, .done("Tuesday it is."))
        XCTAssertEqual(pressed.all, ["Monday", "Tuesday"])
        let message = kit.model.messages[1]
        XCTAssertTrue(message.hasPrefix("Steps: 1 done, 2-4 not run.\n\nThey have just said: \"No, the other one.\"\n"), message)
        XCTAssertTrue(message.contains("button \"Tuesday\""), "with a new list")
    }

    /// In the middle of a long text. Not one letter more goes out.
    func testATextStopsWhereItIs() async throws {
        let note = notes(), mac = mac
        let kit = WholeTaskKit(mac, model: ScriptedModel { [words] turn, _, write in write(turn == 1 ? "@do type \"\(words)\"\n@do done \"There.\"\n" : "@do done \"I stopped there.\"\n") })
        let running = Task { try await kit.run("Write it down") }
        await kit.waitUntil("it types") { mac.value(note).count > 200 }
        try await say("That is enough words, thanks", to: kit)
        let before = mac.value(note).count
        let outcome = try await running.value
        XCTAssertEqual(outcome, .done("I stopped there."))
        XCTAssertLessThanOrEqual(mac.value(note).count, before)
        XCTAssertLessThan(before, words.count)
        XCTAssertTrue(kit.model.messages[1].hasPrefix("Steps: 1 failed (they spoke in the middle of it"), kit.model.messages[1])
    }

    /// The step needs their keyboard, and they go on typing somewhere else. It waits for up to a minute, but not for them to say what they want instead.
    func testAStepThatWaitsForTheirHandsIsNotDone() async throws {
        _ = notes()
        let mac = mac
        mac.addApp("Pages", "com.apple.iWork.Pages", window: "Essay")
        let kit = WholeTaskKit(mac, model: ScriptedModel { turn, _, write in
            if turn == 1 { mac.personGoes(to: "Pages") }
            write(turn == 1 ? "@do key cmd+b\n@do done \"It is bold.\"\n" : "@do done \"I left it.\"\n")
        })
        let typing = Task {
            while !Task.isCancelled {
                mac.personTypes("a")
                try await Task.sleep(for: .milliseconds(100))
            }
        }
        defer { typing.cancel() }
        let running = Task { try await kit.run("Make it bold") }
        await kit.waitUntil("it waits") { kit.stage.waits.contains(.hands) }
        let begin = ContinuousClock.now
        XCTAssertTrue(kit.loop.hear(TheirWords("Leave it as it is"), HandsSettings()))
        let outcome = try await running.value
        XCTAssertEqual(outcome, .done("I left it."))
        XCTAssertLessThan(begin.duration(to: .now), .seconds(3))
        XCTAssertTrue(kit.model.messages[1].hasPrefix("Steps: 1-2 not run."), kit.model.messages[1])
    }

    /// They talk while Claude's step is about to begin, and have it do something else.
    func testAStepThatWasAimedAtIsNotDone() async throws {
        _ = notes()
        let kit = WholeTaskKit(mac, model: ScriptedModel { turn, message, write in
            write(turn == 1 ? "@do click \(message.id(of: "button \"Monday\""))\n@do done \"Monday it is.\"\n" : "@do done \"I left it.\"\n")
        })
        let (rest, loop) = (kit.tools.rest, kit.loop)
        kit.stage.onApproach = { _ in
            rest.isOn = true
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
                MainActor.assumeIsolated { XCTAssertTrue(loop.hear(TheirWords("No, leave that"), HandsSettings())) }
                rest.isOn = false
            }
        }
        let outcome = try await kit.run("Take Monday")
        XCTAssertEqual(outcome, .done("I left it."))
        XCTAssertEqual(pressed.all, [])
        XCTAssertTrue(kit.model.messages[1].hasPrefix("Steps: 1-2 not run."), kit.model.messages[1])
    }
}
