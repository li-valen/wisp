import CoreGraphics
import WispCore
import WispHandsCore
import XCTest
@testable import WispHands

/// With the question before risky steps turned off: what goes for good goes only if they have asked for that.
@MainActor
final class WholeTaskLossTests: XCTestCase {
    private func run(_ request: String, on mac: FakeMac, after last: Exchange? = nil, _ step: @escaping @Sendable (String) -> String) async throws -> WholeTaskKit {
        let kit = WholeTaskKit(mac, model: ScriptedModel { turn, message, write in
            write(turn == 1 ? "\(step(message))\n@do done \"There.\"\n" : "That would lose something, so I left it.")
        })
        kit.loop.settings = HandsSettings(askBeforeRisky: false)
        kit.loop.settings.mayLose = LosingWords.askForIt(request, after: last)
        kit.loop.settings.asked = AskedChanges(in: request, after: last)
        _ = try await kit.run(request)
        return kit
    }

    private func told(_ kit: WholeTaskKit, _ failure: HandsFailure) -> Bool { kit.model.messages.last?.contains(failure.note) == true && kit.model.messages.count == 2 }

    /// An essay that was never saved, and Pages asks about it.
    private func essay(_ lost: CallNotes) -> FakeMac {
        let mac = FakeMac(), window = mac.addApp("Pages", "com.apple.iWork.Pages", window: "Essay")
        let sheet = mac.add("AXSheet", at: CGRect(x: 200, y: 200, width: 500, height: 200), in: window)
        mac.add("AXStaticText", at: CGRect(x: 240, y: 220, width: 400, height: 40), in: sheet) {
            $0.value = "Do you want to save the changes made to the document “Essay”? Your changes will be lost if you don’t save them."
        }
        mac.add("AXButton", "Don’t Save", at: CGRect(x: 240, y: 300, width: 100, height: 24), in: sheet) { $0.act = { _ in lost.all.append("lost") } }
        return mac
    }

    func testATextThatWasNotSavedStays() async throws {
        for (request, isLost) in [("Close all windows", false), ("Close all windows without saving", true)] {
            let lost = CallNotes(), kit = try await run(request, on: essay(lost)) { "@do click " + $0.id(of: "button \"Don") }
            XCTAssertEqual(lost.all, isLost ? ["lost"] : [], request)
            XCTAssertEqual(told(kit, .unwantedLoss), !isLost, request)
        }
        let lost = CallNotes(), asked = Exchange(user: "Close all windows", assistant: "The essay has changes. Close it without saving?")
        _ = try await run("Yes", on: essay(lost), after: asked) { "@do click " + $0.id(of: "button \"Don") }
        XCTAssertEqual(lost.all, ["lost"])
    }

    /// The same button by its key. In a text these keys delete a line, or a word more to the right.
    func testTheKeyForItIsAskedAboutAsTheButtonIs() async throws {
        for (chord, name) in [(KeyChord(.named(.delete), .command), "cmd+delete"), (KeyChord(.character("d"), .command), "cmd+d")] {
            for hasSheet in [true, false] {
                let lost = CallNotes(), mac = hasSheet ? essay(lost) : FakeMac()
                if !hasSheet { mac.putFocus(on: mac.add("AXTextArea", "Body", at: CGRect(x: 0, y: 30, width: 900, height: 700), in: mac.addApp("Pages", "com.apple.iWork.Pages", window: "Essay"))) }
                mac.apps["Pages"]?.shortcuts[chord] = { _ in lost.all.append(name) }
                let kit = WholeTaskKit(mac, model: ScriptedModel { _, _, write in write("@do key \(name)\n@do done \"There.\"\n") })
                var questions: [String] = []
                kit.stage.onConfirm = { questions.append($0.text); return false }
                _ = try await kit.run("Close all windows")
                XCTAssertEqual(questions.count, hasSheet ? 1 : 0, name)
                XCTAssertEqual(lost.all, hasSheet ? [] : [name])
            }
        }
    }

    /// They have begun to write a command, and ask for something else in the same window.
    func testHalfACommandOfTheirsIsNotSentOff() async throws {
        for (line, step, isRun) in [
            ("ann % rm -rf ~/thesis/", "@do type \"ls\\n\"", false), ("ann % ", "@do type \"ls\\n\"", true), ("ann % ", "@do type \"rm -rf ~/thesis\\n\"", false),
        ] {
            let mac = FakeMac(), run = CallNotes(), window = mac.addApp("Terminal", "com.apple.Terminal", window: "zsh")
            let shell = mac.add("AXTextArea", "shell", at: CGRect(x: 0, y: 30, width: 1000, height: 800), in: window) { $0.value = line }
            mac.putFocus(on: shell)
            mac.reacts { if $0.value(shell).hasSuffix("\n") { run.all.append($0.value(shell)) } }
            let kit = try await self.run("List my files here", on: mac) { _ in step }
            XCTAssertEqual(run.all.count, isRun ? 1 : 0, line)
            XCTAssertEqual(told(kit, .unwantedLoss), !isRun, line)
        }
    }

    /// All that is open would go with it.
    func testClaudeDoesNotRestartTheMacByItself() async throws {
        for (request, isDone) in [("Make my Mac faster", false), ("Restart my Mac", true)] {
            let mac = FakeMac(), done = CallNotes()
            mac.addApp("Notes", "com.apple.Notes", window: "Milk")
            mac.addMenu("Apple", [("Restart…", nil)]) { done.all.append($0) }
            let kit = try await run(request, on: mac) { _ in "@do menu \"Apple > Restart\"" }
            XCTAssertEqual(done.all.count, isDone ? 1 : 0, request)
            XCTAssertEqual(told(kit, .unwantedLoss), !isDone, request)
        }
    }
}
