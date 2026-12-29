import CoreGraphics
import XCTest
@testable import HeadStartCore

/// Thousands of made-up holds in any order of events. Whatever happens, these rules hold.
final class RandomHoldsTests: XCTestCase {
    private struct Dice: RandomNumberGenerator {
        var state: UInt64
        mutating func next() -> UInt64 {
            state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            return state ^ (state >> 29)
        }
    }

    private struct Seen {
        var sent: [Int: SpokenWords] = [:]
        var outcomes: [Int: [GuessOutcome]] = [:]
        var sentInHold = 0
        var openedInHold = 0
        var isReleased = false
        var lastLook = 0
        var lastOpening = 0
        var sentAfterRelease = 0
        var lastText = ""
        var rightGuesses = 0
        var opened = 0
    }

    private let texts = [
        "open notes", "open notes and write", "open notes and write a list", "delete the draft now", "don't delete the draft now",
        "Open Notes, and write a list.", "um open notes and write a list", "what is this thing", "",
    ]

    func testRulesHoldInAnyOrderOfEvents() {
        var (sent, right, opened, late) = (0, 0, 0, 0)
        for seed in 1...4000 as ClosedRange<UInt64> {
            var dice = Dice(state: seed &* 0x9E37_79B9_7F4A_7C15)
            var machine = HeadStartMachine(settings: .standard)
            var (now, seen) = (Moment.zero, Seen())
            for _ in 0..<60 {
                now += .milliseconds(Int.random(in: 0...300, using: &dice))
                if Int.random(in: 0..<(machine.isReleased ? 8 : 40), using: &dice) == 0, machine.isHolding {
                    let final = Bool.random(using: &dice) ? seen.lastText : texts.randomElement(using: &dice) ?? ""
                    decide(&machine, final: final, &seen)
                } else {
                    let event = event(&dice, seen, at: now, isHolding: machine.isHolding)
                    let (next, effects) = machine.handling(event, at: now)
                    if case .pressed = event { (seen.sentInHold, seen.openedInHold, seen.isReleased) = (0, 0, false) }
                    if case .released = event { seen.isReleased = true }
                    if case let .heard(text, _) = event { seen.lastText = text }
                    machine = next
                    effects.forEach { note($0, in: machine, &seen) }
                    if case .dropped = event { XCTAssertFalse(machine.isHolding) }
                }
                if let alarm = machine.wakesAt(after: now) { XCTAssertGreaterThan(alarm, now, "or it would never sleep") }
            }
            _ = machine.handling(.dropped, at: now).effects.map { note($0, in: machine, &seen) }
            for number in seen.sent.keys { XCTAssertEqual(seen.outcomes[number]?.count, 1, "seed \(seed)") }
            (sent, right, opened) = (sent + seen.sent.count, right + seen.rightGuesses, opened + seen.opened)
            late += seen.sentAfterRelease
        }
        // Otherwise the rules above were hardly tried.
        XCTAssertGreaterThan(sent, 3000)
        XCTAssertGreaterThan(right, 400)
        XCTAssertGreaterThan(opened, 1000)
        XCTAssertGreaterThan(late, 300)
    }

    private func event(_ dice: inout Dice, _ seen: Seen, at now: Moment, isHolding: Bool) -> HeadStartMachine.Event {
        let mark = ScreenMark(front: "1", displays: [], pointer: .zero, inputs: UInt32.random(in: 0..<20, using: &dice) == 0 ? 1 : 0)
        let number = Int.random(in: 1...12, using: &dice)
        let start = HoldStart(
            mark: mark, mayGuess: Int.random(in: 0..<5, using: &dice) > 0,
            apps: [AppName(name: "Notes", isRunning: Bool.random(using: &dice))]
        )
        switch isHolding ? Int.random(in: 0..<60, using: &dice) : 0 {
        case 0: return .pressed(start)
        case 1: return .dropped
        case 2...4: return .released(mark)
        case 5: return .guessFailed(number, isTurnedAway: Bool.random(using: &dice))
        case 6: return .lookFailed(number)
        case 7, 8: return .appIsFront(Bool.random(using: &dice) ? seen.lastOpening : number, mark)
        case 9: return .appFailed(seen.lastOpening)
        case 10...24: return .looked(Int.random(in: 0..<4, using: &dice) > 0 ? seen.lastLook : number, mark)
        case 25...46: return .woke(mark)
        case 47: return .voice(quietSince: nil)
        case 51: return .settled
        case 48...50: return .voice(quietSince: now - .milliseconds(Int.random(in: 0..<400, using: &dice)))
        default: return .heard(texts.randomElement(using: &dice) ?? "")
        }
    }

    private func note(_ effect: HeadStartMachine.Effect, in machine: HeadStartMachine, _ seen: inout Seen) {
        switch effect {
        case let .guess(number, words, look):
            XCTAssertNil(seen.sent[number], "a number is never used twice")
            XCTAssertEqual(look, seen.lastLook, "always with the latest look")
            XCTAssertEqual(seen.sent.keys.filter { seen.outcomes[$0] == nil }, [], "never two at a time")
            seen.sentAfterRelease += seen.isReleased ? 1 : 0
            seen.sent[number] = SpokenWords(words)
            seen.sentInHold += 1
            XCTAssertLessThanOrEqual(seen.sentInHold, 2)
            XCTAssertGreaterThanOrEqual(SpokenWords(words).count, 4)
        case let .settle(number, outcome):
            seen.outcomes[number, default: []] += [outcome]
        case .bringForward(let number, _):
            seen.lastOpening = number
            seen.openedInHold += 1
            seen.opened += 1
            XCTAssertEqual(seen.openedInHold, 1)
        case .look(let number): seen.lastLook = number
        case .openConnection: break
        }
    }

    private func decide(_ machine: inout HeadStartMachine, final: String, _ seen: inout Seen) {
        let wasReleased = machine.isReleased
        let (next, decision, effects) = machine.deciding(final)
        machine = next
        effects.forEach { note($0, in: machine, &seen) }
        XCTAssertEqual(decision != nil, wasReleased)
        XCTAssertEqual(machine.isHolding, !wasReleased)
        guard let decision else { return }
        XCTAssertEqual(decision.look, seen.lastLook)
        guard let number = decision.guess else { return }
        XCTAssertEqual(seen.sent[number], SpokenWords(final), "only the same words release a guess")
        XCTAssertNil(seen.outcomes[number], "it was not taken back before")
        // Whoever hands it over counts it.
        seen.outcomes[number] = [.right]
        seen.rightGuesses += 1
    }
}
