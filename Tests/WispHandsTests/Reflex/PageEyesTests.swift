import XCTest
@testable import WispHands
@testable import WispHandsCore

/// The script that tells where things are, in real pages: exact places and words, and nothing that anybody has typed.
@MainActor
final class PageEyesTests: XCTestCase {
    private func sight(_ html: String, isApart: Bool = true) async throws -> PageSight {
        let page = try await PageWindow.showing(html)
        let answer = try await page.run(PageLook(address: "page://one/start").call(PageEyes.source), isApart: isApart)
        return try XCTUnwrap(PageSight(answer), answer)
    }

    func testFortyNumbersWithTheirPlaces() async throws {
        let tiles = (1...40).map { "<div class=c style=\"left:\($0 % 10 * 60)px;top:\($0 / 10 * 60)px\">\($0)</div>" }.joined()
        let html = "<!doctype html><title>x</title><style>body{margin:0}.c{position:absolute;width:50px;height:50px;background:#256da8;cursor:pointer}</style>" + tiles
        for isApart in [true, false] {
            let sight = try await sight(html, isApart: isApart)
            let numbers = Dictionary(uniqueKeysWithValues: sight.things.compactMap { thing in Int(thing.words).map { ($0, thing) } })
            XCTAssertEqual(numbers.count, 40)
            XCTAssertEqual(numbers[23]?.place, CGRect(x: 180, y: 120, width: 50, height: 50))
            XCTAssertEqual(numbers[23]?.isPressable, true)
        }
    }

    func testNothingThatWasTypedComesAlong() async throws {
        let sight = try await sight("""
        <!doctype html><title>x</title><label for=a>Street</label><input id=a value="SECRETa1"><input type=password value="SECRETb1" aria-label="SECRETc1">
        <textarea>SECRETd1</textarea><div contenteditable>SECRETe1</div><button>Next</button>
        """)
        XCTAssertFalse(sight.things.contains { $0.words.contains("SECRET") }, "\(sight.things)")
        XCTAssertTrue(sight.things.contains { $0.words == "Next" && $0.kind == .press })
    }

    func testACanvasIsNotTold() async throws {
        let page = try await PageWindow.showing("<!doctype html><title>x</title><body style=\"margin:0\"><canvas style=\"width:100vw;height:60vh;display:block\"></canvas>")
        let answer = try await page.run(PageLook(address: "page://one/start").call(PageEyes.source), isApart: true)
        XCTAssertEqual(answer.split(separator: "\t")[10], "60", "percent of what can be seen")
    }

    func testAnotherPageDoesNotAnswer() async throws {
        let page = try await PageWindow.showing("<!doctype html><title>x</title>Hi")
        let answer = try await page.run(PageLook(address: "https://other.example/").call(PageEyes.source), isApart: true)
        XCTAssertNil(PageSight(answer))
    }

    // MARK: - What Swift makes of an answer

    private let head = "eyes1\t800\t600\t100\t0\t0\tcomplete\t1\t9\t0\t0\t0\t0\n"

    func testReadsNothingThatDoesNotFit() {
        XCTAssertNotNil(PageSight(head + "press\t1\t2\t30\t40\trgb(1, 2, 3)\tp\t4\tGo\n"))
        for wrong in ["", "eyes2" + head.dropFirst(5), head + "press\t1\t2\n", head + "what\t1\t2\t3\t4\t\t\t1\tGo\n", head + "press\tnan\t2\t3\t4\t\t\t1\tGo\n", head + "press\t1\t2\t-3\t4\t\t\t1\tGo\n"] {
            XCTAssertNil(PageSight(String(wrong)), String(wrong))
        }
        XCTAssertNil(PageSight(head + String(repeating: "text\t1\t2\t3\t4\t\t\t1\ta\n", count: 1_501)))
    }

    /// A page may forge its answer. The worst that comes of it is a click elsewhere in the same page.
    func testPlacesAreCutToWhatCanBeSeen() throws {
        let sight = try XCTUnwrap(PageSight(head + "press\t-50\t-50\t100\t100\t\tp\t1\tA\npress\t5000\t5\t10\t10\t\tp\t2\tB\n"))
        XCTAssertEqual(sight.things.map(\.place), [CGRect(x: 0, y: 0, width: 50, height: 50)])
        XCTAssertEqual(sight.place(of: sight.things[0], in: CGRect(x: 100, y: 200, width: 400, height: 300)), CGRect(x: 100, y: 200, width: 25, height: 25))
    }

    func testAHiddenOrCutPageIsNotBelieved() throws {
        for (index, value) in [(9, "1"), (10, "45"), (12, "1")] {
            var fields = head.dropLast().split(separator: "\t", omittingEmptySubsequences: false).map(String.init)
            fields[index] = value
            XCTAssertEqual(try XCTUnwrap(PageSight(fields.joined(separator: "\t"))).isTelling, false, "\(index)")
        }
    }

    // MARK: - Asking

    private let page = ReflexPage(process: 1, kind: .chromium, address: "https://game.example/", view: CGRect(x: 0, y: 0, width: 800, height: 600))

    private final class Counter: @unchecked Sendable { var count = 0 }

    private func gaze(allowed: OSStatus = noErr, _ counter: Counter, _ answer: @escaping @Sendable () throws -> String) -> PageGaze {
        PageGaze(page, line: BrowserLine(permission: { _, asks in XCTAssertFalse(asks, "macOS must never ask in the middle of it"); return allowed }, send: { event, patience in
            counter.count += 1
            XCTAssertLessThan(patience, 0.3)
            let reply = NSAppleEventDescriptor(eventClass: 0, eventID: 0, targetDescriptor: nil, returnID: 0, transactionID: 0)
            reply.setParam(NSAppleEventDescriptor(string: try answer()), forKeyword: BrowserEvent.code("----"))
            return reply
        }))
    }

    func testWithoutPermissionNothingIsAsked() {
        let counter = Counter(), gaze = gaze(allowed: -1744, counter) { "" }
        XCTAssertNil(gaze.look())
        XCTAssertEqual(counter.count, 0)
    }

    func testTheSwitchThatIsOffIsNotTriedAgain() {
        let counter = Counter(), gaze = gaze(counter) { throw PageTrouble.settingOff }
        for _ in 0..<5 { XCTAssertNil(gaze.look()) }
        XCTAssertEqual(counter.count, 1)
    }

    func testAPageThatHangsIsLeftAlone() {
        let counter = Counter(), gaze = gaze(counter) { throw PageTrouble.tookTooLong }
        for _ in 0..<5 { XCTAssertNil(gaze.look()) }
        XCTAssertEqual(counter.count, 2)
    }

    func testTellsWhatIsThere() {
        let counter = Counter(), head = head, gaze = gaze(counter) { head + "press\t1\t2\t30\t40\t\tp\t4\tGo\n" }
        XCTAssertEqual(gaze.look()?.things.map(\.words), ["Go"])
    }
}
