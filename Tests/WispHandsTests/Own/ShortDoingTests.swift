import CoreGraphics
import os
import WispHandsCore
import XCTest
@testable import WispHands

/// What a short command leaves as it was: the numbers of an answer that waits meanwhile, and a window that sleeps behind others.
@MainActor
final class ShortDoingTests: XCTestCase {
    private final class NotedWaking: WindowWaking, @unchecked Sendable {
        let notes = CallNotes(), mac: FakeMac
        init(_ mac: FakeMac) { self.mac = mac }
        func wake(_ window: Int) async -> Bool {
            notes.all.append("capture \(window)")
            return await mac.wake(window)
        }
        func rest() async { await mac.rest() }
    }

    private let area = CGRect(x: 100, y: 100, width: 800, height: 600)
    private let mac = FakeMac(), stage = MacStage(), pressed = CallNotes()

    private func button(_ title: String, at x: Double, in window: MacNode) {
        mac.add("AXButton", title, at: CGRect(x: x, y: 20, width: 100, height: 24), in: window) { [pressed] in $0.act = { _ in pressed.all.append(title) } }
    }

    private func press(at x: Double) -> HandStep { HandStep(.click(.pixel(PicturePixel(x: x, y: 32))), isSafe: true) }

    /// Wisp explains, and is about to click for them. They say "click" on something else, and then no.
    func testTheAnswerThatWaitsKnowsItsNumbersStill() async throws {
        let notes = mac.addApp("Notes", "com.apple.Notes", window: "Groceries")
        button("Share", at: 100, in: notes)
        button("Send", at: 300, in: notes)
        let isDone = OSAllocatedUnfairLock(initialState: false), hasBegun = OSAllocatedUnfairLock(initialState: false)
        let kit = WholeTaskKit(mac, model: ScriptedModel { _, message, write in
            write("You share it up here.\n")
            hasBegun.withLock { $0 = true }
            while !isDone.withLock({ $0 }) { try await Task.sleep(for: .milliseconds(10)) }
            write("@do click \(message.id(of: "button \"Share\""))\n@do done \"There.\"\n")
        })
        var failures = 0
        kit.stage.onFailure = { failures += 1 }
        stage.onConfirm = { _ in false }
        let list = kit.loop.lookAhead()
        await list.isRead(within: .seconds(2))
        let step = press(at: 350), beside = Task {
            while !hasBegun.withLock({ $0 }) { try await Task.sleep(for: .milliseconds(10)) }
            let end = try await OwnSteps(tools: kit.tools, stage: stage).run(on: [FakeMac.screen], asksBeforeRisky: true) { _ in [step] }
            isDone.withLock { $0 = true }
            return end
        }
        let end = try await kit.run("How do I share this? Do it for me")
        let no = try await beside.value
        XCTAssertEqual(no, .stopped(.declined))
        XCTAssertEqual(end, .done("There."))
        XCTAssertEqual(pressed.all, ["Share"])
        XCTAssertEqual(failures, 0)
        XCTAssertEqual(kit.model.messages.count, 1, "No second look")
    }

    /// Another window lay there when the last question was asked. That says nothing about a click that they ask for now.
    func testWhatLayThereAtTheLastQuestionDoesNotCount() async throws {
        let notes = mac.addApp("Notes", "com.apple.Notes", window: "Groceries"), kit = WholeTaskKit(mac, model: ScriptedModel { _, _, write in write("Hm.") })
        button("Share", at: 100, in: notes)
        let call = mac.float("Call", at: CGRect(x: 80, y: 0, width: 200, height: 80))
        _ = try await kit.run("What is this?")
        mac.lock.withLock { mac.floating = nil }
        mac.remove(call.id)
        _ = try await OwnSteps(tools: kit.tools, stage: stage).run(on: [FakeMac.screen], asksBeforeRisky: true) { [step = press(at: 150)] _ in [step] }
        XCTAssertEqual(pressed.all, ["Share"])
    }

}
