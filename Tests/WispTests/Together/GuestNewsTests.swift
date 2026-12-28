import WispCore
import WispDoor
import WispHandsCore
import XCTest
@testable import Wisp

/// What the person hears while Claude Code is served: whatever is about their own windows, boards and clipboard. And what that one does not hear.
@MainActor
final class GuestNewsTests: DoorTogetherCase {
    /// Works for as long as the test wants. The person goes on with something else all the time.
    private final class SlowHands: NotedHands, @unchecked Sendable {
        nonisolated(unsafe) var onStep: @MainActor (HandCommand) async -> Void = { _ in }
        override func perform(_ command: HandCommand, aim: Aim, through gate: InputGate) async throws -> HandsEffect {
            await onStep(command)
            return try await super.perform(command, aim: aim, through: gate)
        }
    }

    // MARK: - News

    /// It may have been a call.
    func testAnAppThatWentBackIsToldToThePersonAndNotToTheGuest() async throws {
        let hands = SlowHands(), app = try await open(hands)
        hands.onStep = { _ in app.wentBack(getpid()) }
        for wish in [DoorWish.steps(["key cmd+n"]), .ask("Make a new one")] {
            app.notice = nil
            if case .ask = wish { answer("Sure.\n@do key cmd+n\n@do done \"There is a new one.\"") }
            let end = await call(wish)
            XCTAssertFalse(end.hasFailed, end.text)
            XCTAssertTrue(app.notice?.hasSuffix("is behind your window.") == true, "\(app.notice ?? "nothing")")
            XCTAssertFalse(end.text.contains("is behind"), end.text)
            try await eventually("the guest has gone") { app.door.guest == nil }
        }
        await app.shutdown()
    }

    /// Where their own app has gone is theirs to know, also if whoever had it done has stopped or left by then.
    func testTheirNewsStaysWhenTheGuestStops() async throws {
        let hands = SlowHands(), app = try await open(hands)
        hands.onStep = { _ in
            app.wentBack(getpid())
            do { try await Task.sleep(for: .seconds(5)) } catch { return }
        }
        answer("Sure.\n@do key cmd+n\n@do done \"There is a new one.\"")
        let running = begin(.ask("Make a new one"))
        try await eventually("they are told") { app.notice?.hasSuffix("is behind your window.") == true }
        _ = await call(.stop)
        _ = await running.value
        try await eventually("the guest has gone") { app.door.guest == nil }
        XCTAssertTrue(app.notice?.hasSuffix("is behind your window.") == true, "\(app.notice ?? "nothing")")
        app.cancel()
        XCTAssertNil(app.notice, "Their own stop takes it away")
        await app.shutdown()
    }

    // MARK: - The clipboard

    /// Steps from the door copied over it without a word, whatever the person was doing.
    func testWhatThePersonHasCopiedStaysOrTheyAreTold() async throws {
        for isBusy in [true, false] {
            let hands = CopyingHands(isBusy: isBusy), app = try await open(hands)
            app.notice = nil
            let end = await call(.steps(["key cmd+c"]))
            XCTAssertEqual(hands.copies, isBusy ? 0 : 1)
            XCTAssertEqual(end.hasFailed, isBusy, end.text)
            if isBusy { XCTAssertTrue(end.text.contains(HandsFailure.theirClipboard.note), end.text) }
            XCTAssertEqual(app.notice, isBusy ? nil : AppState.wordsForClipboard)
            XCTAssertFalse(end.text.contains(AppState.wordsForClipboard))
            await app.shutdown()
        }
    }

    func testTheSameForATaskInWords() async throws {
        let hands = CopyingHands(isBusy: false), app = try await open(hands)
        answer("Sure.\n@do key cmd+c\n@do done \"It is done.\"")
        let end = await call(.ask("Move it over there"))
        XCTAssertEqual(end.text.components(separatedBy: "\n").first, "Sure. It is done.")
        XCTAssertEqual(app.notice, AppState.wordsForClipboard)
        await app.shutdown()
    }

    /// Notes each copy, as the counter of the real clipboard does. Whoever is busy has pressed something a moment ago.
    private final class CopyingHands: NotedHands, @unchecked Sendable {
        private let lock = NSLock(), types: Bool
        private var count = 0
        var copies: Int { lock.withLock { count } }
        init(isBusy: Bool) {
            types = isBusy
            super.init()
            place = { .behind }
        }
        @MainActor override var tools: HandsTools {
            let since: @Sendable () -> Duration = { [types] in types ? .milliseconds(1) : .seconds(1_000) }
            return HandsTools(listing: self, hands: self, settling: self, watcher: watcher, poster: self, person: Person(
                quiet: { .seconds(20) }, mouseQuiet: { .seconds(20) }, sinceInput: { .seconds(1_000) }, sinceTyping: { .seconds(1_000) }, sinceScroll: since, sinceSwitch: { .seconds(1_000) }, clipboard: { [self] in copies }
            ))
        }
        override func perform(_ command: HandCommand, aim: Aim, through gate: InputGate) async throws -> HandsEffect {
            lock.withLock { count += 1 }
            return try await super.perform(command, aim: aim, through: gate)
        }
    }
}
