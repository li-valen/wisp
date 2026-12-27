import Foundation
import XCTest
@testable import WispHands
@testable import WispHandsCore

/// The question to a browser, and every answer that is none. Nothing is ever sent here.
final class BrowserLineTests: XCTestCase {
    private final class Asked: @unchecked Sendable {
        private let lock = NSLock()
        private var notes: [String] = []
        var all: [String] { lock.withLock { notes } }
        func add(_ note: String) { lock.withLock { notes.append(note) } }
    }

    private func reply(_ text: String? = nil, error: Int32? = nil) -> NSAppleEventDescriptor {
        let reply = NSAppleEventDescriptor(
            eventClass: BrowserEvent.code("aevt"), eventID: BrowserEvent.code("ansr"), targetDescriptor: nil, returnID: 1, transactionID: 0
        )
        if let text { reply.setParam(NSAppleEventDescriptor(string: text), forKeyword: BrowserEvent.code("----")) }
        if let error { reply.setParam(NSAppleEventDescriptor(int32: error), forKeyword: BrowserEvent.code("errn")) }
        return reply
    }

    private func trouble(_ line: BrowserLine, _ kind: BrowserKind = .chromium) async -> PageTrouble? {
        do {
            _ = try await line.answer("look()", from: 7, kind)
            return nil
        } catch { return error as? PageTrouble }
    }

    // MARK: - The question

    func testTheScriptGoesToThePageInFront() throws {
        let safari = BrowserEvent.run("look()", in: .safari, 7), chrome = BrowserEvent.run("look()", in: .chromium, 7)
        XCTAssertEqual([safari.eventClass, safari.eventID], ["sfri", "dojs"].map(BrowserEvent.code))
        XCTAssertEqual(safari.paramDescriptor(forKeyword: BrowserEvent.code("----"))?.stringValue, "look()")
        XCTAssertEqual(safari.paramDescriptor(forKeyword: BrowserEvent.code("dcnm"))?.descriptorType, BrowserEvent.code("obj "))
        XCTAssertEqual([chrome.eventClass, chrome.eventID], ["CrSu", "ExJa"].map(BrowserEvent.code))
        XCTAssertEqual(chrome.paramDescriptor(forKeyword: BrowserEvent.code("JvSc"))?.stringValue, "look()")
        let tab = try XCTUnwrap(chrome.paramDescriptor(forKeyword: BrowserEvent.code("----")))
        XCTAssertEqual(tab.forKeyword(BrowserEvent.code("seld"))?.typeCodeValue, BrowserEvent.code("acTa"))
        let window = try XCTUnwrap(tab.forKeyword(BrowserEvent.code("from")))
        XCTAssertEqual(window.forKeyword(BrowserEvent.code("seld"))?.int32Value, 1)
    }

    func testWhatClaudeWritesIsDataAndNoCode() {
        let call = PageQuestion(.name("a\"})+alert(1)//\n\u{2028}é"), address: "http://a.example:81/b?c=1").call("look")
        XCTAssertEqual(call, #"look({"limit":12000,"milliseconds":400,"page":"a\u002eexample\u003a81\u002fb","text":"a\u0027\u007d\u0029\u002balert\u00281\u0029\u002f\u002f \u00e9"})"#)
        XCTAssertTrue(PageQuestion(.place(x: .nan, y: 7), address: "").call("look").hasSuffix(#""page":"","x":0,"y":1.000000})"#))
    }

    // MARK: - The answer

    func testTheAnswerComesBack() async throws {
        nonisolated(unsafe) let reply = reply("Page: Shop")
        let line = BrowserLine(permission: { _, _ in noErr }, send: { _, _ in reply })
        let answer = try await line.answer("look()", from: 7, .safari)
        XCTAssertEqual(answer, "Page: Shop")
    }

    func testTheSettingIsKnownByTheNumberOfEachBrowser() async {
        for (number, kind, expected) in [
            (Int32(12), BrowserKind.chromium, PageTrouble.settingOff), (8, .safari, .settingOff), (13, .chromium, .refused), (8, .chromium, .failed(8)),
            (-1743, .safari, .notAllowed), (-1712, .chromium, .tookTooLong), (-1728, .chromium, .failed(-1728)),
        ] {
            nonisolated(unsafe) let reply = reply(error: number)
            let found = await trouble(BrowserLine(permission: { _, _ in noErr }, send: { _, _ in reply }), kind)
            XCTAssertEqual(found, expected, "\(number) from \(kind)")
        }
        let failed = await trouble(BrowserLine(permission: { _, _ in noErr }, send: { _, _ in throw NSError(domain: NSOSStatusErrorDomain, code: -1712) }))
        XCTAssertEqual(failed, .tookTooLong)
        nonisolated(unsafe) let nothing = reply()
        let empty = await trouble(BrowserLine(permission: { _, _ in noErr }, send: { _, _ in nothing }))
        XCTAssertEqual(empty, .failed(0))
    }

    // MARK: - macOS's own question

    func testMacOSAsksOnceAndOnlyWhenItHasTo() async throws {
        let asked = Asked()
        nonisolated(unsafe) let reply = reply("Page: Shop")
        let line = BrowserLine(permission: { _, asks in
            asked.add(asks ? "asks the person" : "looks")
            return asks ? noErr : -1744
        }, send: { _, _ in
            asked.add("sends")
            return reply
        })
        _ = try await line.answer("look()", from: 7, .chromium)
        XCTAssertEqual(asked.all, ["looks", "asks the person", "sends"])
    }

    /// The click on Allow would end the task, because the person uses the mouse.
    func testInTheMiddleOfATaskMacOSAsksNothing() async {
        let asked = Asked()
        nonisolated(unsafe) let reply = reply("Page: Shop")
        let line = BrowserLine(permission: { _, asks in
            asked.add(asks ? "asks the person" : "looks")
            return -1744
        }, send: { _, _ in
            asked.add("sends")
            return reply
        })
        do {
            _ = try await line.answer("look()", from: 7, .chromium, mayAsk: false)
            XCTFail("There is no answer yet")
        } catch { XCTAssertEqual(error as? PageTrouble, .notAsked) }
        XCTAssertEqual(asked.all, ["looks"])
    }

    func testAfterANoNothingIsSentAndNobodyIsAskedAgain() async {
        let asked = Asked()
        nonisolated(unsafe) let reply = reply("Page: Shop")
        let line = BrowserLine(permission: { _, asks in
            asked.add(asks ? "asks the person" : "looks")
            return -1743
        }, send: { _, _ in
            asked.add("sends")
            return reply
        })
        let found = await trouble(line)
        XCTAssertEqual(found, .notAllowed)
        XCTAssertEqual(asked.all, ["looks"])
    }

    func testSomebodyWhoDoesNotAnswerMacOSStillGetsAnAnswer() async {
        nonisolated(unsafe) let reply = reply("Page: Shop")
        var line = BrowserLine(permission: { _, asks in
            if asks { Thread.sleep(forTimeInterval: 0.5) }
            return asks ? noErr : -1744
        }, send: { _, _ in reply })
        line.consent = .milliseconds(30)
        let found = await trouble(line)
        XCTAssertEqual(found, .unanswered)
    }

    func testAStopDoesNotWaitForTheBrowser() async throws {
        nonisolated(unsafe) let reply = reply("Page: Shop")
        let line = BrowserLine(permission: { _, _ in noErr }, send: { _, _ in
            Thread.sleep(forTimeInterval: 1)
            return reply
        })
        let started = ContinuousClock.now
        let work = Task { try await line.answer("look()", from: 7, .chromium) }
        try await Task.sleep(for: .milliseconds(50))
        work.cancel()
        let result = await work.result
        XCTAssertThrowsError(try result.get()) { XCTAssertTrue($0 is CancellationError, "\($0)") }
        XCTAssertLessThan(started.duration(to: .now), .milliseconds(700))
    }
}
