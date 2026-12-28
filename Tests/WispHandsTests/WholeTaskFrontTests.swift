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

    // MARK: - What comes up while they type (what else may come, and stays there: WholeTaskCallTests)

    /// A link that starts an app, which takes three seconds. Nobody goes by that any more, but they are in the middle of a sentence.
    func testAnAppThatComesLateGoesBackAtOnce() async throws {
        let mac = mac, link = CGRect(x: 100, y: 20, width: 120, height: 24)
        mac.add("AXLink", "Open in Figma", at: link, in: mac.addApp("Safari", "com.apple.Safari", window: "Drawing")) {
            $0.act = { mac in
                mac.apps["Figma"]?.launched = .now
                DispatchQueue.global().asyncAfter(deadline: .now() + 3) { mac.switchTo("Figma") }
            }
        }
        let essay = text("Essay", in: mac.addApp("Pages", "com.apple.iWork.Pages", window: "Essay"))
        let chat = text("Comment", in: mac.addApp("Figma", "com.figma.Desktop", window: "Drawing"))
        let kit = WholeTaskKit(mac, model: ScriptedModel { turn, message, write in
            guard turn == 1 else { return write("It starts.") }
            mac.personGoes(to: "Pages")
            try await Task.sleep(for: .milliseconds(600))
            write("@do click \(message.id(of: "link \"Open in Figma\""))\n@do wait 4\n")
        })
        let writer = Task { try await Task.sleep(for: .milliseconds(300)); return try await write(for: .seconds(6)) }
        _ = try await kit.run("Open the drawing")
        let count = try await writer.value
        XCTAssertLessThanOrEqual(mac.value(chat).count, 3)
        XCTAssertGreaterThanOrEqual(mac.value(essay).count, count - 3)
        XCTAssertEqual(mac.frontName, "Pages")
        XCTAssertEqual(kit.stage.wentBack, [mac.apps["Figma"]?.pid], "They are told")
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

    /// Return in Spotlight, and the app needs a moment. The letters before it were its name.
    func testAnAppThatTheyHaveStartedThemselvesMayCome() async throws {
        let mac = mac
        _ = text("Note", in: mac.addApp("Notes", "com.apple.Notes", window: "Groceries"))
        mac.addApp("Pages", "com.apple.iWork.Pages", window: "Essay")
        mac.addApp("Zoom", "us.zoom.xos", window: "Meeting")
        let kit = WholeTaskKit(mac, model: ScriptedModel { turn, _, write in
            guard turn == 1 else { return write("There.") }
            mac.personGoes(to: "Pages")
            write("@do type \"Milk\"\n")
            try await Task.sleep(for: .milliseconds(600))
            mac.personTypes("zoom")
            mac.personPresses(KeyChord(.named(.enter)))
            try await Task.sleep(for: .milliseconds(1_200))
            mac.switchTo("Zoom")
            try await Task.sleep(for: .milliseconds(400))
        })
        _ = try await kit.run("Add milk")
        XCTAssertEqual(mac.frontName, "Zoom")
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

    func testATextStopsAsSoonAsAnotherAppIsInFront() async throws {
        for isSwipe in [false, true] {
            let mac = FakeMac(), area = area
            let note = mac.add("AXTextArea", "Note", at: area, in: mac.addApp("Notes", "com.apple.Notes", window: "Groceries"))
            let chat = mac.add("AXTextArea", "Message", at: area, in: mac.addApp("Messages", "com.apple.MobileSMS", window: "Ann"))
            [note, chat].forEach(mac.putFocus)
            let words = String(repeating: "word ", count: 200)
            let kit = WholeTaskKit(mac, model: ScriptedModel { turn, _, write in
                guard turn == 1 else { return write("Hm.") }
                write("@do type \"\(words)\"\n@do done \"There.\"\n")
            })
            mac.reacts { mac in
                guard mac.items[note.id]?.value?.count ?? 0 >= 100 else { return }
                mac.onChange = nil
                if isSwipe { mac.personSwipes(to: "Messages") } else { mac.switchTo("Messages") }
            }
            _ = try await kit.run("Write it down")
            XCTAssertEqual(mac.value(chat), "", "a swipe \(isSwipe)")
            XCTAssertGreaterThanOrEqual(mac.value(note).count, 100)
        }
    }

    // MARK: - A click in the middle of a loan

    func testAClickDuringALoanIsDoneAfterIt() async throws {
        let mac = mac, saved = CallNotes(), save = KeyChord(.character("s"), .command)
        _ = text("Note", in: mac.addApp("Notes", "com.apple.Notes", window: "Groceries", shortcuts: [save: { _ in saved.all.append("saved") }]))
        let paper = mac.addApp("Pages", "com.apple.iWork.Pages", window: "Essay")
        let first = text("First", in: paper, at: CGRect(x: 100, y: 100, width: 800, height: 200))
        let second = text("Second", in: paper, at: CGRect(x: 100, y: 400, width: 800, height: 200))
        mac.putFocus(on: first)
        mac.lock.withLock {
            mac.onLoan = { mac in
                mac.onLoan = nil
                mac.personClicks(second)
                mac.personTypes("T")
            }
        }
        let kit = WholeTaskKit(mac, model: ScriptedModel { turn, _, write in
            guard turn == 1 else { return write("There.") }
            mac.personGoes(to: "Pages")
            mac.personTypes("One.")
            mac.personRests()
            write("@do key cmd+s\n")
            try await Task.sleep(for: .milliseconds(500))
            mac.personTypes("wo.")
            mac.personRests()
            write("@do done \"Saved.\"\n")
        })
        _ = try await kit.run("Save it")
        XCTAssertEqual([mac.value(first), mac.value(second)], ["One.", "Two."])
        XCTAssertEqual(saved.all, ["saved"], "and the step is done all the same")
    }

    // MARK: - The pointer

    /// They read the article beside the table with the wheel, and the next turn of it is for the article.
    func testThePointerIsBackAfterAScroll() async throws {
        let mac = mac, place = CGPoint(x: 1000, y: 400)
        let numbers = mac.addApp("Numbers", "com.apple.iWork.Numbers", window: "Table"), article = mac.addApp("Preview", "com.apple.Preview", window: "Source.pdf")
        mac.lock.withLock {
            mac.items[numbers.id]?.frame = CGRect(x: 0, y: 0, width: 700, height: 900)
            mac.items[article.id]?.frame = CGRect(x: 700, y: 0, width: 700, height: 900)
        }
        mac.personMoves(to: place)
        mac.personRests()
        let kit = WholeTaskKit(mac, model: ScriptedModel { _, _, write in write("Moment.\n@do scroll down 5\n@do done \"There.\"\n") })
        _ = try await kit.run("Find the row for June")
        XCTAssertEqual(mac.pointer, place)
        XCTAssertGreaterThan(mac.scrolled["Numbers"] ?? 0, 0)
    }
}
