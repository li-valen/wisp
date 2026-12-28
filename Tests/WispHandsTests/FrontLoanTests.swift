import CoreGraphics
import WispHandsCore
import XCTest
@testable import WispHands

/// One step that cannot be done from behind: the task works in Mail, the person writes in Pages, and a PDF lies beside their text, over Mail.
final class FrontLoanTests: XCTestCase {
    private let mac = FakeMac()
    private var mail = MacNode(mac: FakeMac(), id: 0), letter = MacNode(mac: FakeMac(), id: 0), subject = MacNode(mac: FakeMac(), id: 0)
    private let new = KeyChord(.character("n"), .command)
    private let done = CallNotes()

    private func row(_ y: Double) -> CGRect { CGRect(x: 100, y: y, width: 300, height: 24) }

    override func setUp() {
        let done = done
        mail = mac.addApp("Mail", "com.apple.mail", window: "Inbox", shortcuts: [
            new: { mac in done.all.append("new in \(mac.frontName ?? "")") }, KeyChord(.character("a"), .command): { _ in },
        ])
        subject = mac.add("AXTextField", "Subject", at: row(140), in: mail)
        letter = mac.add("AXTextArea", "Letter", at: row(200), in: mac.addApp("Pages", "com.apple.iWork.Pages", window: "Letter"))
        mac.addApp("Preview", "com.apple.Preview", window: "Offer.pdf")
        mac.putFocus(on: letter)
    }

    private func bench(_ gate: InputGate? = nil, sleep: @escaping InputRunner.Sleep = InputRunner.exactSleep) async throws -> Bench {
        mac.bringUp(mail.id)
        let reader = ElementReader(desktop: mac, waking: mac)
        let list = try await reader.preview(isNew: true)
        await reader.adopt(list)
        await reader.work(in: list.app)
        mac.personGoes(to: "Preview")
        mac.personGoes(to: "Pages")
        mac.personRests()
        let hands = MacHands(
            desktop: mac, node: { await reader.node(for: $0) }, apps: mac, fronts: mac.fronts, lender: mac.lender, waking: mac,
            pauseInputMethod: { nil }, sleep: sleep
        )
        return Bench(hands: hands, reader: reader, gate: gate ?? InputGate(poster: mac))
    }

    private struct Bench {
        let hands: MacHands<FakeMac>, reader: ElementReader<FakeMac>, gate: InputGate

        @discardableResult
        func perform(_ command: HandCommand, mayTakeFront: Bool = true) async throws -> HandsEffect {
            let aim = try await reader.aim(command, on: [FakeMac.screen])
            return try await hands.perform(command, aim: aim, mayTakeFront: mayTakeFront, through: gate)
        }
    }

    private func assertFails<Failure: Error & Equatable>(
        with expected: Failure, line: UInt = #line, _ work: () async throws -> HandsEffect
    ) async {
        do {
            _ = try await work()
            XCTFail("it was done", line: line)
        } catch { XCTAssertEqual(error as? Failure, expected, "\(error)", line: line) }
    }

    private func assertEverythingIsBack(line: UInt = #line) {
        XCTAssertEqual(mac.frontName, "Pages", line: line)
        XCTAssertNil(mac.holding, line: line)
        XCTAssertEqual(mac.pointer, CGPoint(x: 1500, y: 950), line: line)
    }

    // MARK: - What happens in which order

    func testAShortcutIsDoneInFrontAndEverythingGoesBack() async throws {
        let bench = try await bench(), before = mac.order
        try await bench.perform(.key(new))
        XCTAssertEqual(done.all, ["new in Mail"])
        XCTAssertEqual(mac.loans, ["hold", "forward", "front Pages", "windows", "let go"])
        assertEverythingIsBack()
        XCTAssertEqual(mac.order, before, "the PDF still lies beside their text")
    }

    func testThePointerGoesBackAfterADoubleClick() async throws {
        mac.add("AXRow", "Monday", at: row(100), in: mail) { $0.act = { [done] _ in done.all.append("click") } }
        let bench = try await bench()
        try await bench.perform(.click(.element(ElementID(1)), .double))
        XCTAssertEqual(done.all, ["click", "click"])
        XCTAssertEqual(mac.loans, ["hold", "forward", "pointer", "front Pages", "windows", "let go"])
        assertEverythingIsBack()
    }

    func testThePointerStaysWhereThePersonMovedIt() async throws {
        let bench = try await bench(), place = CGPoint(x: 700, y: 20)
        mac.reacts { $0.personMoves(to: place) }
        mac.add("AXRow", "Monday", at: row(100), in: mail) { $0.act = { _ in } }
        try await bench.perform(.click(.pixel(PicturePixel(x: 150, y: 110)), .double))
        XCTAssertEqual(mac.pointer, place)
        XCTAssertEqual(mac.frontName, "Pages")
    }

    /// The person uses another window of the very app.
    func testAnotherWindowOfTheSameAppGetsTheKeysBack() async throws {
        let other = mac.openWindow("Re: Rent", in: "Mail"), bench = try await bench()
        mac.personClicks(other)
        mac.personRests()
        try await bench.perform(.key(new))
        XCTAssertEqual(done.all, ["new in Mail"])
        XCTAssertEqual([mac.frontName ?? "", "\(mac.apps["Mail"]?.window ?? 0)"], ["Mail", "\(other.id)"])
        XCTAssertEqual(mac.order.first, other.id)
    }

    /// Their window has the keys again afterwards, and its app names that one: nobody else could tell what has come up. It may take a moment.
    func testAWindowThatComesUpInTheAppThatTheyUseIsTold() async throws {
        let other = mac.openWindow("Re: Rent", in: "Mail"), bench = try await bench(), pid = try XCTUnwrap(mac.apps["Mail"]?.pid)
        mac.personClicks(other)
        mac.personRests()
        for delay in [0, 0.12] {
            let open: FakeMac.Action = { $0.openWindow("New Message", in: "Mail") }, mac = mac
            mac.lock.withLock {
                mac.apps["Mail"]?.shortcuts[new] = { delay == 0 ? open($0) : DispatchQueue.global().asyncAfter(deadline: .now() + delay) { open(mac) } }
            }
            let effect = try await bench.perform(.key(new)), message = try XCTUnwrap(mac.apps["Mail"]?.windows.last)
            XCTAssertEqual(mac.item(MacNode(mac: mac, id: message))?.title, "New Message")
            XCTAssertEqual([effect, .opened(pid, window: other.id)], [.opened(pid, window: message), .opened(pid, window: mac.apps["Mail"]?.window)])
        }
        let nothing = try await bench.perform(.key(KeyChord(.character("a"), .command)))
        XCTAssertEqual(nothing, .done)
    }

    /// A step that opens another app: whoever follows it decides who gets the front.
    func testAThirdAppThatHasComeUpStays() async throws {
        mac.lock.withLock { mac.apps["Mail"]?.shortcuts[new] = { $0.switchTo("Preview") } }
        let bench = try await bench()
        try await bench.perform(.key(new))
        XCTAssertEqual(mac.frontName, "Preview")
        XCTAssertNil(mac.holding)
    }

    // MARK: - Whatever goes wrong

    func testALoanGivesBackAfterAnError() async throws {
        let bench = try await bench()
        mac.addMenu("File", [("Close", "w")]) { _ in }
        await assertFails(with: HandsFailure.noSuchMenu) { try await bench.perform(.menu(["File", "Export"])) }
        assertEverythingIsBack()
    }

    /// Also: `perform` returns only once everything is back.
    func testALoanGivesBackAfterAStopAndACancel() async throws {
        for isStop in [true, false] {
            let bench = try await bench(), mac = mac
            let text = String(repeating: "word ", count: 200), field = HandTarget.element(ElementID(1))
            mac.change(subject) { $0.isDeaf = true }
            mac.loans = []
            let running = Task { try await bench.perform(.type(text: text, into: field)) }
            while !mac.postedToScreen.contains(.text(String(text.prefix(20)))) { await Task.yield() }
            if isStop { try bench.gate.stop(.escape) }
            running.cancel()
            let result = await running.result
            XCTAssertThrowsError(try result.get())
            XCTAssertEqual(mac.loans.suffix(2), ["windows", "let go"])
            XCTAssertEqual(mac.frontName, "Pages")
            mac.forgetEvents()
        }
    }

    func testAWindowThatDoesNotComeForwardIsCovered() async throws {
        let bench = try await bench()
        mac.onLoan = { $0.bringForward("Preview") }
        await assertFails(with: HandsFailure.covered) { try await bench.perform(.key(new)) }
        XCTAssertEqual(done.all, [])
        XCTAssertNil(mac.holding)
    }

    /// The button has got the press, so nothing may be done a second time, although no event went out.
    func testWhatWasPressedBeforeTheyTypeIsNotPressedAgain() async throws {
        let sent = CallNotes(), button = mac.add("AXButton", "Send", at: row(100), in: mail) { $0.act = { _ in sent.all.append("sent") } }
        let bench = try await bench(), mac = mac
        do {
            _ = try await bench.hands.loan.run(bench.gate) { [gate = bench.gate] sleep in
                _ = try button.isPressed(through: gate)
                mac.personTypes("x")
                try await sleep(.zero)
            }
            XCTFail("it was not broken off")
        } catch { XCTAssertEqual(error as? HandsFailure, .interrupted, "\(error)") }
        XCTAssertEqual(sent.all, ["sent"])
        XCTAssertEqual(mac.value(letter), "x")
    }

    /// A call has come up over the window of the task since it was aimed at.
    func testNothingIsClickedInAWindowOfAnotherApp() async throws {
        mac.add("AXRow", "Monday", at: row(100), in: mail) { $0.act = { [done] _ in done.all.append("click") } }
        let bench = try await bench(), call = mac.float("Call", at: CGRect(x: 100, y: 90, width: 200, height: 50))
        mac.add("AXButton", "Hang up", at: row(100), in: call) { $0.act = { [done] _ in done.all.append("hung up") } }
        let pixel = HandTarget.pixel(PicturePixel(x: 150, y: 110)), end = HandTarget.pixel(PicturePixel(x: 200, y: 310))
        for command in [HandCommand.click(pixel, .double), .drag(from: pixel, to: end), .drag(from: end, to: pixel)] {
            await assertFails(with: HandsFailure.covered) { try await bench.perform(command) }
        }
        XCTAssertEqual(done.all, [])
        XCTAssertEqual(mac.postedToScreen, [])
        XCTAssertEqual(mac.frontName, "Pages")
    }

    /// It was judged as a Return in the subject, and the cursor is in the message by now.
    func testAReturnInALoanGoesWhereItWasAimedAtOrNowhere() async throws {
        let other = mac.openWindow("Re: Rent", in: "Mail"), message = mac.add("AXTextArea", "Message", at: row(300), in: mail)
        let bench = try await bench()
        mac.personClicks(other)
        mac.personRests()
        for (focus, isThere) in [(subject, true), (message, false)] {
            mac.lock.withLock { mac.setFocus(to: focus.id) }
            mac.forgetEvents()
            let aim = try await bench.reader.aim(.type(text: "\n", into: .element(ElementID(1))), on: [FakeMac.screen])
            do {
                _ = try await bench.hands.perform(.type(text: "\n"), aim: aim, mayTakeFront: true, through: bench.gate)
                XCTAssertTrue(isThere)
            } catch { XCTAssertEqual(isThere ? nil : error as? HandsFailure, .noFocus, "\(error)") }
            XCTAssertEqual(mac.postedToScreen, isThere ? [.keyDown(KeyChord(.named(.enter))), .keyUp(KeyChord(.named(.enter)))] : [])
        }
        XCTAssertEqual(mac.value(message), "")
    }

    // MARK: - The person's keys

    func testAKeyDuringALoanReachesThePersonsAppAndNotTheTasks() async throws {
        let bench = try await bench(), before = mac.value(letter)
        mac.change(subject) { $0.isDeaf = true }
        let once = CallNotes()
        mac.reacts { mac in
            guard mac.frontName == "Mail", once.all.isEmpty else { return }
            once.all.append("typed")
            mac.personTypes("hi")
        }
        let text = String(repeating: "word ", count: 100)
        await assertFails(with: HandsFailure.interrupted) { try await bench.perform(.type(text: text, into: .element(ElementID(1)))) }
        XCTAssertEqual(mac.value(letter), before + "hi")
        XCTAssertFalse(mac.value(subject).contains("hi"))
        XCTAssertLessThan(mac.value(subject).count, 60, "it ends with the piece that is out")
        assertEverythingIsBack()
    }

    /// Before anything was posted: then the step is tried again later.
    func testAKeyWhileTheWindowComesForwardOnlyPutsItOff() async throws {
        let bench = try await bench()
        mac.onLoan = { mac in
            mac.personTypes("x")
            mac.bringForward("Preview")
        }
        await assertFails(with: NeedsHands()) { try await bench.perform(.key(new)) }
        XCTAssertEqual(mac.value(letter), "x")
        XCTAssertEqual(done.all, [])
    }

    /// Nothing around it has to work for that: the app of the task hangs, and the limit gives everything back.
    func testNothingGoesToThePersonsAppOnceTheTimeIsOver() async throws {
        let bench = try await bench(), mac = mac
        mac.change(subject) { $0.isDeaf = true }
        mac.onLoan = { mac in DispatchQueue.global().asyncAfter(deadline: .now() + 0.3) { mac.personTypes("a") } }
        let slow: InputRunner.Sleep = { time in if time == .milliseconds(4) { try await Task.sleep(for: .seconds(3)) } }
        let late = MacHands(
            desktop: mac, node: { [bench] in await bench.reader.node(for: $0) }, apps: mac, fronts: mac.fronts, lender: mac.lender, waking: mac,
            pauseInputMethod: { nil }, sleep: slow
        )
        let running = Task { [mac] in
            let command = HandCommand.type(text: "Rent for March", into: .element(ElementID(1)))
            let aim = try await bench.reader.aim(command, on: [FakeMac.screen])
            mac.loans = []
            _ = try await late.perform(command, aim: aim, mayTakeFront: true, through: bench.gate)
        }
        try await Task.sleep(for: .milliseconds(2_300))
        XCTAssertEqual(mac.frontName, "Pages", "given back although the step still hangs")
        XCTAssertNil(mac.holding)
        XCTAssertEqual(mac.value(letter), "a")
        let posted = mac.postedToScreen
        let result = await running.result
        XCTAssertThrowsError(try result.get()) { XCTAssertEqual($0 as? HandsFailure, .interrupted) }
        XCTAssertEqual(mac.postedToScreen, posted, "and it does nothing more")
        XCTAssertEqual(mac.value(letter), "a")
    }

    /// The person uses another window of the very app that hangs.
    func testAtTheLimitTheirKeysGoToTheirWindowOfTheSameApp() async throws {
        let other = mac.openWindow("Re: Rent", in: "Mail"), reply = mac.add("AXTextArea", "Message", at: row(300), in: other), mac = mac
        mac.putFocus(on: reply)
        mac.change(subject) { $0.isDeaf = true }
        let slow: InputRunner.Sleep = { time in if time == .milliseconds(4) { try await Task.sleep(for: .seconds(3)) } }
        let bench = try await bench(sleep: slow)
        mac.personClicks(other)
        mac.personRests()
        mac.onLoan = { mac in DispatchQueue.global().asyncAfter(deadline: .now() + 0.3) { mac.personTypes("a") } }
        let running = Task { try await bench.perform(.type(text: "Rent for March", into: .element(ElementID(1)))) }
        try await Task.sleep(for: .milliseconds(2_200))
        XCTAssertEqual(mac.value(reply), "a")
        XCTAssertFalse(mac.value(subject).contains("a"), mac.value(subject))
        XCTAssertEqual(mac.apps["Mail"]?.window, other.id)
        _ = await running.result
    }

    func testAFieldThatDoesNotTakeTheFocusIsTypedIntoWithALoan() async throws {
        let bench = try await bench()
        mac.change(subject) { $0.wantsClick = true }
        try await bench.perform(.type(text: "Rent", into: .element(ElementID(1))))
        XCTAssertEqual(mac.value(subject), "Rent")
        XCTAssertEqual(mac.value(letter), "")
        assertEverythingIsBack()
    }

    /// Moves are not held back. What is dragged would be dropped wherever they have taken the pointer.
    func testADragGoesBackIfTheyMoveTheMouse() async throws {
        let mac = mac, place = CGPoint(x: 900, y: 30), moved = CallNotes()
        mac.add("AXRow", "Report.pdf", at: row(100), in: mail)
        let bench = try await bench(sleep: { _ in
            guard mac.posted.count >= 10, moved.all.isEmpty else { return }
            moved.all.append("moved")
            mac.personMoves(to: place)
        })
        let start = HandTarget.pixel(PicturePixel(x: 150, y: 110)), end = HandTarget.pixel(PicturePixel(x: 200, y: 310))
        await assertFails(with: HandsFailure.interrupted) { try await bench.perform(.drag(from: start, to: end)) }
        let first = CGPoint(x: 150.5, y: 110.5)
        XCTAssertEqual(mac.posted.suffix(2), [.drag(.left, to: first), .buttonUp(.left, at: first)])
        XCTAssertEqual(mac.frontName, "Pages")
    }

    // MARK: - In front

    /// What was dragged would be dropped wherever the pointer is.
    func testInFrontThePointerGoesBackAfterAClickOrAScrollAndNotAfterADrag() async throws {
        mac.add("AXRow", "Monday", at: row(100), in: mail) { $0.act = { _ in } }
        let bench = try await bench(), start = mac.pointer
        let pixel = HandTarget.pixel(PicturePixel(x: 150, y: 110)), end = HandTarget.pixel(PicturePixel(x: 200, y: 310))
        mac.bringUp(mail.id)
        try await bench.perform(.click(pixel))
        XCTAssertEqual([mac.pointer, start], [start, start])
        try await bench.perform(.scroll(.down, steps: 1, at: pixel))
        XCTAssertEqual(mac.pointer, start, "or the next turn of their wheel would go there")
        try await bench.perform(.drag(from: pixel, to: end))
        XCTAssertEqual(mac.pointer, CGPoint(x: 200.5, y: 310.5))
        XCTAssertEqual(mac.loans, ["pointer", "pointer"], "nothing is held back, and nothing changes places")
    }

    /// Whoever begins to type in the window stops the step at its next pause.
    func testInFrontAKeyOfTheirsStopsALongText() async throws {
        let bench = try await bench()
        mac.bringUp(mail.id)
        mac.reacts { mac in if mac.value(self.subject).count == 40 { mac.personPresses(KeyChord(.named(.home))) } }
        await assertFails(with: HandsFailure.interrupted) {
            try await bench.perform(.type(text: String(repeating: "word ", count: 100), into: .element(ElementID(1))))
        }
        XCTAssertEqual(mac.value(subject).count, 40)
        XCTAssertNil(mac.holding)
    }

    // MARK: - When there is none

    func testNoLoanAcrossDesktops() async throws {
        let bench = try await bench()
        mac.moveToAnotherDesktop(mail)
        await assertFails(with: HandsFailure.onlyInFront) { try await bench.perform(.key(new)) }
        XCTAssertEqual(mac.loans, [])
    }

    func testNoLoanWithoutHoldingTheKeys() async throws {
        let bench = try await bench()
        mac.letsHold = false
        await assertFails(with: HandsFailure.onlyInFront) { try await bench.perform(.key(new)) }
        XCTAssertEqual(mac.loans, [])
        XCTAssertEqual(done.all, [])
    }

    func testALoanDoesNotBeginIfTheyMovedWhileItAimed() async throws {
        let bench = try await bench(), mac = mac
        let causes: [(String, () -> Void)] = [
            ("moved", { mac.personMoves(to: .zero) }), ("typed", { mac.personTypes("x") }), ("a menu", { mac.isMenuOpen = true }),
            ("Wisp's panel", { mac.openOwnPanel(true) }),
        ]
        for (name, cause) in causes {
            mac.personRests()
            (mac.isMenuOpen, mac.isOwnPanelOpen) = (false, false)
            cause()
            await assertFails(with: NeedsHands()) { try await bench.perform(.key(new)) }
            XCTAssertEqual(mac.loans, [], name)
        }
        (mac.isMenuOpen, mac.isOwnPanelOpen) = (false, false)
        mac.personRests()
        await assertFails(with: NeedsHands()) { try await bench.perform(.key(new), mayTakeFront: false) }
        mac.putFocus(on: mac.add("AXTextField", at: row(300), in: MacNode(mac: mac, id: mac.root(of: letter.id))) { $0.subrole = "AXSecureTextField" })
        await assertFails(with: NeedsHands()) { try await bench.perform(.key(new)) }
        XCTAssertEqual(mac.loans, [], "never while they may be typing a password")
    }

    // MARK: - What has to be typed for real

    func testAFieldThatDidNotTakeTheTextGetsItOnce() async throws {
        let bench = try await bench()
        mac.change(subject) { ($0.isDeaf, $0.value) = (true, "old") }
        try await bench.perform(.type(text: "Rent", into: .element(ElementID(1))))
        XCTAssertEqual(mac.value(subject), "Rent")
        XCTAssertEqual(mac.value(letter), "")
        assertEverythingIsBack()
    }
}
