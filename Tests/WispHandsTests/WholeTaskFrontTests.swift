import CoreGraphics
import WispHandsCore
import XCTest
@testable import WispHands

/// Something comes to the front in the middle of what the person types, or in the middle of what Wisp types. And a click of theirs while Wisp has the front.
@MainActor
final class WholeTaskFrontTests: XCTestCase {
    private let area = CGRect(x: 100, y: 100, width: 800, height: 600)
    private let mac = FakeMac()

    private func text(_ name: String, in window: MacNode, at frame: CGRect? = nil) -> MacNode {
        let node = mac.add("AXTextArea", name, at: frame ?? area, in: window)
        mac.putFocus(on: node)
        return node
    }

    private func write(for time: Duration, every pause: Duration = .milliseconds(100)) async throws -> Int {
        let end = ContinuousClock.now + time
        var count = 0
        while ContinuousClock.now < end {
            mac.personTypes("x")
            count += 1
            try await Task.sleep(for: pause)
        }
        return count
    }

    // MARK: - What comes up while they type

    /// A link that starts an app, which takes three seconds. Nobody goes by that any more, but they are in the middle of a sentence.
    func testAnAppThatComesLateGoesBackAtOnce() async throws {
        let mac = mac, link = CGRect(x: 100, y: 20, width: 120, height: 24)
        mac.add("AXLink", "Open in Zoom", at: link, in: mac.addApp("Safari", "com.apple.Safari", window: "Meeting")) {
            $0.act = { mac in DispatchQueue.global().asyncAfter(deadline: .now() + 3) { mac.switchTo("Zoom") } }
        }
        let essay = text("Essay", in: mac.addApp("Pages", "com.apple.iWork.Pages", window: "Essay"))
        let chat = text("Chat", in: mac.addApp("Zoom", "us.zoom.xos", window: "Meeting"))
        let kit = WholeTaskKit(mac, model: ScriptedModel { turn, message, write in
            guard turn == 1 else { return write("It starts.") }
            mac.personGoes(to: "Pages")
            try await Task.sleep(for: .milliseconds(600))
            write("@do click \(message.id(of: "link \"Open in Zoom\""))\n@do wait 4\n")
        })
        let writer = Task { try await Task.sleep(for: .milliseconds(300)); return try await write(for: .seconds(6)) }
        _ = try await kit.run("Open the meeting")
        let count = try await writer.value
        XCTAssertLessThanOrEqual(mac.value(chat).count, 3)
        XCTAssertGreaterThanOrEqual(mac.value(essay).count, count - 3)
        XCTAssertEqual(mac.frontName, "Pages")
        XCTAssertEqual(kit.stage.wentBack, [mac.apps["Zoom"]?.pid], "They are told, because it may be a call")
    }

    /// The same soon after the click: then the task goes on there, and nobody is told of it.
    func testAnAppThatAStepBringsUpIsWorkedInAllTheSame() async throws {
        let mac = mac, link = CGRect(x: 100, y: 20, width: 120, height: 24)
        mac.add("AXLink", "Map", at: link, in: mac.addApp("Safari", "com.apple.Safari", window: "Meeting")) {
            $0.act = { mac in DispatchQueue.global().asyncAfter(deadline: .now() + 0.3) { mac.switchTo("Maps") } }
        }
        let essay = text("Essay", in: mac.addApp("Pages", "com.apple.iWork.Pages", window: "Essay"))
        let search = text("Search", in: mac.addApp("Maps", "com.apple.Maps", window: "Map"))
        let kit = WholeTaskKit(mac, model: ScriptedModel { turn, message, write in
            guard turn == 1 else { return write("@do type \(message.id(of: "area \"Search\"")) \"Lisbon\"\n@do done \"There.\"\n") }
            mac.personGoes(to: "Pages")
            try await Task.sleep(for: .milliseconds(600))
            write("@do click \(message.id(of: "link \"Map\""))\n@do wait 1\n")
        })
        let writer = Task { try await Task.sleep(for: .milliseconds(300)); return try await write(for: .seconds(3)) }
        let outcome = try await kit.run("Find Lisbon on the map")
        _ = try await writer.value
        XCTAssertEqual(outcome, .done("There."))
        XCTAssertTrue(mac.value(search).hasSuffix("Lisbon"), mac.value(search))
        XCTAssertLessThanOrEqual(mac.value(search).count, "Lisbon".count + 3)
        XCTAssertGreaterThan(mac.value(essay).count, 20)
        XCTAssertEqual(kit.stage.wentBack, [])
    }

    /// They read, and whatever comes up may stay: it can be a call.
    func testNobodyIsTakenBackWhoIsNotTyping() async throws {
        let mac = mac
        _ = text("Note", in: mac.addApp("Notes", "com.apple.Notes", window: "Groceries"))
        mac.addApp("Pages", "com.apple.iWork.Pages", window: "Essay")
        mac.addApp("FaceTime", "com.apple.FaceTime", window: "Ann")
        let kit = WholeTaskKit(mac, model: ScriptedModel { _, _, write in
            mac.personGoes(to: "Pages")
            write("@do type \"Milk\"\n")
            try await Task.sleep(for: .milliseconds(2_600))
            mac.switchTo("FaceTime")
            try await Task.sleep(for: .milliseconds(400))
        })
        _ = try await kit.run("Add milk")
        XCTAssertEqual(mac.frontName, "FaceTime")
        XCTAssertEqual(kit.stage.wentBack, [])
    }

    /// Opened behind for them, and it needs longer than anybody has watched so far.
    func testAnAppThatStartsForAVeryLongTimeStaysBehindToo() async throws {
        let late = LateFront(mac.fronts, sinceSwitch: mac.person.sinceSwitch, sinceTyping: mac.person.sinceTyping), mac = mac
        let essay = text("Essay", in: mac.addApp("Pages", "com.apple.iWork.Pages", window: "Essay"))
        let word = text("Doc", in: mac.addApp("Word", "com.microsoft.Word", window: "Document1"))
        let pids = try [XCTUnwrap(mac.apps["Pages"]?.pid), XCTUnwrap(mac.apps["Word"]?.pid)]
        late.watch(pids[1], for: .milliseconds(300), orUntilItCame: .seconds(5), since: .now, theirs: pids[0], toldWithin: HandsTiming.desktop)
        _ = try await write(for: .milliseconds(900))
        mac.switchTo("Word")
        _ = try await write(for: .milliseconds(900))
        XCTAssertEqual(mac.frontName, "Pages")
        XCTAssertLessThanOrEqual(mac.value(word).count, 4)
        XCTAssertGreaterThan(mac.value(essay).count, 10)
        // Once it has come up, that was it. From then on they can be there without having gone there with a key that Wisp knows.
        try await Task.sleep(for: .milliseconds(100))
        mac.switchTo("Word")
        try await Task.sleep(for: .milliseconds(400))
        XCTAssertEqual(mac.frontName, "Word")
    }

    // MARK: - What comes up while Wisp types

    // MARK: - A click in the middle of a loan

    // MARK: - The pointer

}
