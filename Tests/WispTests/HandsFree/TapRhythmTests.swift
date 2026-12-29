import WispCore
import XCTest
@testable import Wisp

/// Three taps as people make them: quick, slow and uneven, with each kind of shortcut. The time is real, because the panel waits by it.
@MainActor
final class TapRhythmTests: HandsFreeTestCase {
    /// How long the keys are down, and how long they are up after that, in milliseconds.
    private typealias Rhythm = [(down: Int, up: Int)]

    private static let rhythms: [(name: String, taps: Rhythm)] = [
        ("quick", [(70, 90), (70, 90), (70, 0)]),
        ("ordinary", [(110, 260), (110, 270), (110, 0)]),
        ("slow", [(170, 420), (170, 440), (170, 0)]),
        ("quick, and late with the third", [(80, 110), (80, 450), (90, 0)]),
        ("late with the second", [(90, 450), (80, 100), (90, 0)]),
        ("long presses", [(260, 200), (300, 200), (260, 0)]),
        ("stays on the third", [(90, 200), (90, 200), (480, 0)]),
        ("stays on the second", [(90, 200), (440, 250), (90, 0)]),
        ("stays on the first", [(430, 200), (100, 250), (100, 0)]),
    ]
    private static let shortcuts: [(shortcut: TalkShortcut, down: FakeKeyboard.Move, up: FakeKeyboard.Move)] = [
        (.standard, .hold([.control, .option]), .hold([])), (.rightOption, .hold(.rightOption), .hold([])), (.f5, .keyDown, .keyUp),
    ]
    private static let step = 10

    private var opened = 0

    private func app(with shortcut: TalkShortcut) async throws -> AppState {
        let app = try await ready([.silence, .silence, .silence, .silence, .silence])
        opened = 0
        app.onDoublePress = { [weak self] in self?.opened += 1 }
        if shortcut != .standard { app.shortcuts.choose(shortcut) }
        return app
    }

    /// The made-up keyboard goes by the real clock here, as a press does.
    private func wait(_ milliseconds: Int, on app: AppState) async throws {
        let end = ContinuousClock.now + .milliseconds(milliseconds)
        repeat {
            try await Task.sleep(until: min(end, .now + .milliseconds(Self.step)), clock: .continuous)
            keyboard.time = .now
            app.gate.hotkey.checkHold()
        } while ContinuousClock.now < end
    }

    private func play(_ taps: Rhythm, with keys: (shortcut: TalkShortcut, down: FakeKeyboard.Move, up: FakeKeyboard.Move), on app: AppState) async throws {
        for tap in taps {
            keyboard.time = .now
            keyboard.play([keys.down], on: app.gate.hotkey)
            try await wait(tap.down, on: app)
            keyboard.play([keys.up], on: app.gate.hotkey)
            try await wait(tap.up, on: app)
        }
    }

    func testThreeTapsAlwaysListenAndNeverOpenThePanel() async throws {
        for keys in Self.shortcuts {
            for rhythm in Self.rhythms {
                let app = try await app(with: keys.shortcut), name = "\(keys.shortcut.name), \(rhythm.name)"
                try await play(rhythm.taps, with: keys, on: app)
                XCTAssertTrue(app.isHandsFree, name)
                XCTAssertEqual(app.phase, .idle, name)
                try await Task.sleep(for: TapsInARow.wait(lag: ChordState.loneWait) + .milliseconds(50))
                XCTAssertEqual(opened, 0, name)
                XCTAssertTrue(app.isHandsFree, name)
                await app.shutdown()
            }
        }
    }

    func testTwoTapsOpenThePanelOnceNoThirdCanCome() async throws {
        for keys in Self.shortcuts {
            for rhythm in Self.rhythms.prefix(3) {
                let app = try await app(with: keys.shortcut), name = "\(keys.shortcut.name), \(rhythm.name)"
                try await play([rhythm.taps[0], (rhythm.taps[1].down, 0)], with: keys, on: app)
                try await wait(Int(TapsInARow.longestGap / .milliseconds(1)) - 20, on: app)
                XCTAssertEqual(opened, 0, "\(name): a third one can still come")
                try await eventually("it opens", within: 1) { self.opened == 1 }
                XCTAssertFalse(app.isHandsFree, name)
                // Now it is too late, and it does not begin behind the open panel.
                try await play([(80, 0)], with: keys, on: app)
                XCTAssertFalse(app.isHandsFree, name)
                await app.shutdown()
            }
        }
    }

    /// Whoever holds the keys behind two taps and says something has asked it.
    func testAHoldWithWordsBehindTwoTapsIsAQuestion() async throws {
        answer("It is.")
        let app = try await app(with: .standard)
        ears.turns = [.silence, .silence, Self.says([("where is it", 20)])]
        try await play([(80, 120), (80, 120), (1_100, 0)], with: Self.shortcuts[0], on: app)
        try await eventually("it was answered", within: 6) { app.conversation.exchanges.count == 1 }
        XCTAssertFalse(app.isHandsFree)
        XCTAssertEqual(opened, 0)
        await app.shutdown()
    }

    /// Nothing got through for a moment, and then all of it at once: the panel does not get in front of the tap.
    func testABusyMacDoesNotOpenThePanelEither() async throws {
        let app = try await app(with: .standard), keys = Self.shortcuts[0]
        try await play([(80, 120), (80, 0)], with: keys, on: app)
        usleep(800_000)
        try await Task.sleep(for: .milliseconds(30))
        try await play([(80, 0)], with: keys, on: app)
        XCTAssertTrue(app.isHandsFree)
        try await Task.sleep(for: .milliseconds(700))
        XCTAssertEqual(opened, 0)
        await app.shutdown()
    }
}
