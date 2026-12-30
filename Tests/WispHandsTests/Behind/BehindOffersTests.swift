import CoreGraphics
import WispHandsCore
import XCTest
@testable import WispHands

/// What elements do by themselves while the person has something else in front.
final class BehindOffersTests: XCTestCase {
    private let one = BehindBench.one

    private func assertOpensOnce(_ bench: BehindBench, _ command: HandCommand, line: UInt = #line) async throws {
        try await bench.perform(command)
        XCTAssertEqual(bench.done.all, ["open"], line: line)
        bench.assertNothingMoved(line: line)
    }

    // MARK: - Double and right clicks

    func testADoubleClickOpensWhatOffersThat() async throws {
        let bench = BehindBench(), row = bench.mac.add("AXRow", "Offer.pdf", at: BehindBench.row(100), in: bench.mail)
        let icon = bench.mac.add("AXImage", "Offer.pdf", at: BehindBench.row(100), in: row)
        bench.mac.offers(.open, icon) { [done = bench.done] mac in
            done.all.append("open")
            mac.openWindow("Offer.pdf", in: "Mail")
        }
        try await bench.begin()
        try await assertOpensOnce(bench, .click(one, .double))
    }

    func testADoubleClickThatNothingOffersNeedsTheHands() async throws {
        let bench = BehindBench()
        bench.mac.add("AXRow", "Offer.pdf", at: BehindBench.row(100), in: bench.mail)
        try await bench.begin()
        await bench.assertFails(with: NeedsHands()) { try await bench.perform(.click(self.one, .double)) }
    }

    private func benchWithMenu() async throws -> (BehindBench, MacNode) {
        let bench = BehindBench(), row = bench.mac.add("AXRow", "Offer.pdf", at: BehindBench.row(100), in: bench.mail)
        bench.mac.offers(.showMenu, row) { [done = bench.done] mac in
            mac.openMenu(at: CGPoint(x: 100, y: 100), ["Rename", "Archive"], hangingFrom: row) { done.all.append($1) }
        }
        try await bench.begin()
        return (bench, row)
    }

    func testARightClickShowsTheMenuOnceTheirHandsRest() async throws {
        let (bench, _) = try await benchWithMenu()
        await bench.assertFails(with: NeedsHands()) { try await bench.perform(.click(self.one, .right)) }
        XCTAssertNil(bench.mac.menu)
        try await bench.perform(.click(one, .right), mayTakeFront: true)
        XCTAssertNotNil(bench.mac.menu)
        bench.assertNothingMoved()
    }

    /// It has their keyboard, so it goes as soon as they are back.
    func testTheMenuGoesOnceTheyDoSomething() async throws {
        let (bench, _) = try await benchWithMenu()
        try await bench.perform(.click(one, .right), mayTakeFront: true)
        bench.mac.personTypes("x")
        let end = ContinuousClock.now + .seconds(2)
        while bench.mac.menu != nil, .now < end { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertNil(bench.mac.menu)
        XCTAssertEqual(bench.done.all, [])
    }

    func testNoMenuIsShownFromAnotherDesktop() async throws {
        let (bench, _) = try await benchWithMenu()
        bench.mac.moveToAnotherDesktop(bench.mail)
        await bench.assertFails(with: HandsFailure.onlyInFront) { try await bench.perform(.click(self.one, .right), mayTakeFront: true) }
        XCTAssertNil(bench.mac.menu)
    }

    // MARK: - Numbers

    func testASliderTakesANumber() async throws {
        let bench = BehindBench(), slider = bench.mac.add("AXSlider", "Volume", at: BehindBench.row(100), in: bench.mail) { $0.value = "10" }
        try await bench.begin()
        try await bench.perform(.type(text: "40%", into: one))
        XCTAssertEqual(bench.mac.value(slider), "40.0")
        await bench.assertFails(with: HandsFailure.wantsNumber) { try await bench.perform(.type(text: "loud", into: self.one)) }
        bench.assertNothingMoved()
    }

    func testAStepperGoesStepByStep() async throws {
        let bench = BehindBench(), stepper = bench.mac.add("AXIncrementor", "Copies", at: BehindBench.row(100), in: bench.mail) { $0.value = "2" }
        for (action, by) in [(AccessAction.increment, 2), (.decrement, -2)] {
            bench.mac.offers(action, stepper) { mac in mac.change(stepper) { $0.value = "\((Int($0.value ?? "") ?? 0) + by)" } }
        }
        try await bench.begin()
        try await bench.perform(.type(text: "8", into: one))
        XCTAssertEqual(bench.mac.value(stepper), "8")
        try await bench.perform(.type(text: "4", into: one))
        XCTAssertEqual(bench.mac.value(stepper), "4")
        await bench.assertFails(with: HandsFailure.wantsNumber, "it stands beside it") { try await bench.perform(.type(text: "7", into: self.one)) }
    }

    // MARK: - Text on another desktop

    private func benchFarAway(_ role: String = "AXTextField", confirms: Bool = true, change: (inout FakeMac.Item) -> Void = { _ in }) async throws -> (BehindBench, MacNode) {
        let bench = BehindBench(), field = bench.mac.add(role, "Subject", at: BehindBench.row(100), in: bench.mail) { $0.value = "Old"; change(&$0) }
        if confirms { bench.mac.offers(.confirm, field) { [done = bench.done, mail = bench.mail] mac in
            done.all.append(mac.value(field))
            mac.change(mail) { $0.title = "Found" }
        } }
        try await bench.begin()
        // Its app names another window, so no key would get there.
        let other = bench.mac.openWindow("Drafts", in: "Mail")
        bench.mac.lock.withLock {
            bench.mac.away.insert(bench.mail.id)
            bench.mac.order.removeAll { $0 == bench.mail.id }
            bench.mac.apps["Mail"]?.window = other.id
        }
        return (bench, field)
    }

    func testAFieldTakesItsTextAndReturnWithoutAnyKey() async throws {
        let (bench, field) = try await benchFarAway()
        bench.mac.lock.withLock { bench.mac.apps["Mail"]?.window = nil }
        try await bench.perform(.type(text: "New\n", into: one))
        XCTAssertEqual(bench.mac.value(field), "New")
        XCTAssertEqual(bench.done.all, ["New"])
        bench.assertNothingMoved()
    }

    func testNothingIsWrittenIfItsReturnCouldNotBeDone() async throws {
        let (bench, field) = try await benchFarAway(confirms: false)
        bench.mac.lock.withLock { bench.mac.apps["Mail"]?.window = nil }
        await bench.assertFails(with: HandsFailure.onlyInFront) { try await bench.perform(.type(text: "New\n", into: self.one)) }
        XCTAssertEqual(bench.mac.value(field), "Old")
    }

    func testAPasswordFieldNeverTakesOne() async throws {
        let (bench, field) = try await benchFarAway { ($0.subrole, $0.value) = ("AXSecureTextField", "") }
        await bench.assertFails(with: HandsFailure.passwordField) { try await bench.perform(.type(text: "hunter2", into: self.one)) }
        XCTAssertEqual(bench.mac.value(field), "")
    }
}
