import WispCore
import XCTest
@testable import Wisp

/// Whole questions with other keys, from the key press on.
@MainActor
final class ShortcutQuestionTests: ShortcutAppCase {
    private func saved(_ shortcut: TalkShortcut) throws {
        try settings().set(try JSONEncoder().encode(shortcut), forKey: ShortcutStore.defaultsKey)
    }

    func testAQuestionWithAnOrdinaryKey() async throws {
        try saved(.f5)
        let app = try app()
        XCTAssertEqual(app.shortcutName, "F5")
        fake.play([.keyDown], on: app.gate.hotkey)
        XCTAssertEqual(app.phase, .listening)
        try await Task.sleep(for: .milliseconds(600))
        fake.play([.keyDown, .keyUp], on: app.gate.hotkey)
        try await eventually("it was answered") { app.lastReply == "From the API." && app.phase == .idle }
        XCTAssertEqual(StubAPI.questions.count, 1)
        await app.shutdown()
        XCTAssertFalse(fake.isKeyRegistered, "The key is free again after quitting")
    }

    func testTypingWithRightOptionOpensNoMicrophone() async throws {
        try saved(.rightOption)
        let app = try app()
        fake.play([.hold(.rightOption), .wait(100), .type, .wait(80), .hold([])], on: app.gate.hotkey)
        XCTAssertEqual(ears.microphones.count, 0)
        XCTAssertEqual(app.phase, .idle)
        fake.play([.hold(.rightOption), .wait(180)], on: app.gate.hotkey)
        XCTAssertEqual(ears.microphones.count, 1)
        XCTAssertEqual(app.phase, .listening)
        await app.shutdown()
    }

    func testChangingTheShortcutDuringAHoldClosesTheMicrophone() async throws {
        let app = try app()
        var interrupts = 0
        let interrupt = app.gate.hotkey.onInterrupt
        app.gate.hotkey.onInterrupt = { interrupts += 1; interrupt?() }
        fake.play([.hold([.control, .option])], on: app.gate.hotkey)
        try await Task.sleep(for: .milliseconds(400))
        XCTAssertEqual(app.phase, .listening)
        app.shortcuts.choose(.rightOption)
        fake.play([.hold([]), .wait(200)], on: app.gate.hotkey)
        XCTAssertEqual(interrupts, 1)
        XCTAssertEqual(ears.microphones.count, 1)
        XCTAssertNotNil(ears.microphones.first?.stoppedAt)
        XCTAssertEqual(app.phase, .idle)
        XCTAssertEqual(app.shortcutName, "Right Option")
        try await Task.sleep(for: .milliseconds(200))
        XCTAssertEqual(StubAPI.questions.count, 0)
        await app.shutdown()
    }

    func testTwoQuickTapsOpenThePanelWithEveryShortcut() async throws {
        let taps: [(TalkShortcut, [FakeKeyboard.Move], [FakeKeyboard.Move])] = [
            (.standard, [.hold([.control, .option])], [.hold([])]), (.rightOption, [.hold(.rightOption)], [.hold([])]),
            (.globe, [.hold(.fn)], [.hold([])]), (.f5, [.keyDown], [.keyUp]),
        ]
        for (shortcut, down, up) in taps {
            try saved(shortcut)
            let app = try app()
            var opened = 0
            app.onDoublePress = { opened += 1 }
            for _ in 0..<2 {
                fake.play(down + [.wait(80)] + up + [.wait(100)], on: app.gate.hotkey)
                if !shortcut.isLone { try await Task.sleep(for: .milliseconds(50)) }
            }
            try await eventually("\(shortcut.name) opens it") { opened == 1 }  // a third tap may still come
            if shortcut.isLone { XCTAssertEqual(ears.microphones.count, 0, shortcut.name) }
            XCTAssertEqual(app.phase, .idle)
            await app.shutdown()
        }
        XCTAssertEqual(StubAPI.questions.count, 0)
    }

    func testNoWordsNamesTheKeys() async throws {
        try saved(.f5)
        let app = try app(SpokenScript(voiceEnds: .milliseconds(100), wordLag: .seconds(9), finalLag: .milliseconds(10), finalText: ""))
        fake.play([.keyDown], on: app.gate.hotkey)
        try await Task.sleep(for: .milliseconds(450))
        fake.play([.keyUp], on: app.gate.hotkey)
        try await eventually("it said so") { app.phase == .failed("Wisp did not hear any words. Keep F5 down while you talk.") }
        await app.shutdown()
    }

    func testLockingTheMacEndsRecording() async throws {
        let app = try app()
        app.shortcuts.record()
        app.gate.onLock?()
        XCTAssertEqual(app.shortcuts.stage, .resting)
        await app.shutdown()
    }
}
