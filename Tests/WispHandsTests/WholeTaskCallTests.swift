import CoreGraphics
import WispHandsCore
import XCTest
@testable import WispHands

/// An app comes to the front while the person types and Wisp works behind that. Only what Wisp has caused goes back. A call, a reminder and what they have
/// started themselves stay, and so does whatever nobody can tell.
@MainActor
final class WholeTaskCallTests: XCTestCase {
    private let area = CGRect(x: 100, y: 100, width: 800, height: 600)
    private var mac = FakeMac()

    /// - Returns: Where the task works, behind the essay that they write.
    private func desk() {
        mac = FakeMac()
        let notes = mac.addApp("Notes", "com.apple.Notes", window: "Groceries")
        mac.add("AXButton", "Share", at: CGRect(x: 100, y: 20, width: 120, height: 24), in: notes) { $0.act = { _ in } }
        mac.add("AXLink", "The recipe", at: CGRect(x: 300, y: 20, width: 120, height: 24), in: notes) { $0.act = { _ in } }
        for node in [mac.add("AXTextArea", "Note", at: area, in: notes), mac.add("AXTextArea", "Essay", at: area, in: mac.addApp("Pages", "com.apple.iWork.Pages", window: "Essay"))] {
            mac.putFocus(on: node)
        }
    }

    /// They write in Pages. Wisp does the step, and `comes` says what comes up how much later.
    /// - Returns: What is in front half a second after that, while they still write.
    private func front(
        after step: String, isAskedFor: Bool = false, _ comes: @escaping @Sendable (FakeMac) async throws -> Void
    ) async throws -> (name: String?, wentBack: Int) {
        let mac = mac, hasGone = Flag(), kit = WholeTaskKit(mac, model: ScriptedModel { turn, message, write in
            // Before a message in a chat Claude looks once more, because they were busy meanwhile.
            guard turn == 1 || message.hasPrefix("Steps: 1 not run") else { return write("There.") }
            mac.personGoes(to: "Pages")
            hasGone.isOver = true
            // What brings them there is no sign that they start something later.
            try await Task.sleep(for: .milliseconds(700))
            write(step.replacingOccurrences(of: "SHARE", with: message.id(of: "button")).replacingOccurrences(of: "LINK", with: message.id(of: "link")) + "\n")
            try await comes(mac)
            try await Task.sleep(for: .milliseconds(500))
            mac.lock.withLock { mac.seenAtLast = mac.front }
        })
        let asking = Task {
            // They say "open Notes" in the meantime.
            while !hasGone.isOver { try await Task.sleep(for: .milliseconds(5)) }
            try await Task.sleep(for: .milliseconds(900))
            if isAskedFor { kit.tools.letsStay() }
        }
        let writer = Task {
            while !Task.isCancelled {
                // Later they would only keep the task waiting.
                if hasGone.isOver, mac.lock.withLock({ mac.seenAtLast }) == nil { mac.personTypes("x") }
                try await Task.sleep(for: .milliseconds(80))
            }
        }
        _ = try await kit.run("Add milk")
        [asking, writer].forEach { $0.cancel() }
        return (mac.lock.withLock { mac.seenAtLast }, kit.stage.wentBack.count)
    }

    private static func comes(_ name: String, after time: Int, launched: Int? = nil) -> @Sendable (FakeMac) async throws -> Void {
        { mac in
            if let launched {
                try await Task.sleep(for: .milliseconds(launched))
                mac.lock.withLock { mac.apps[name]?.launched = .now }
            }
            try await Task.sleep(for: .milliseconds(time - (launched ?? 0)))
            mac.switchTo(name)
        }
    }

    // MARK: - What stays

    /// Wisp only writes, which opens nothing.
    func testWhatComesByItselfStaysInFront() async throws {
        for (name, id) in [("FaceTime", "com.apple.FaceTime"), ("Reminders", "com.apple.reminders"), ("Backup", "com.example.backup"), ("Google Chrome", "com.google.Chrome")] {
            desk()
            mac.addApp(name, id, window: "Ann")
            let (front, wentBack) = try await front(after: "@do type \"Milk\"", Self.comes(name, after: 400))
            XCTAssertEqual(front, name)
            XCTAssertEqual(wentBack, 0, name)
        }
    }

    /// The very moment in which Wisp clicks on something. That may be what has brought it up, but if not, they miss a call.
    func testACallStaysInFrontAlsoRightAfterAClick() async throws {
        for (name, id) in [
            ("FaceTime", "com.apple.FaceTime"), ("Phone", "com.apple.mobilephone"), ("zoom.us", "us.zoom.xos"), ("Microsoft Teams", "com.microsoft.teams2"),
            ("Reminders", "com.apple.reminders"), ("Slack", "com.tinyspeck.slackmacgap"), ("Discord", "com.hnc.Discord"), ("WhatsApp", "net.whatsapp.WhatsApp"), ("Webex", "Cisco-Systems.Spark"),
            ("Safari", "com.apple.Safari"),
        ] {
            desk()
            mac.addApp(name, id, window: "Ann is calling")
            let (front, _) = try await front(after: "@do click SHARE\n@do wait 0.3", Self.comes(name, after: 200))
            // A browser is where the task goes on then, and from there on it is a window of the task.
            if name != "Safari" { XCTAssertEqual(front, name) }
        }
    }

    /// Clicked in the Dock while Wisp works. They write on until it is there.
    func testAnAppThatTheyHaveStartedThemselvesStaysInFront() async throws {
        desk()
        mac.addApp("Photoshop", "com.adobe.Photoshop", window: "Untitled")
        let (front, wentBack) = try await front(after: "@do type \"Milk\"") { mac in
            try await Task.sleep(for: .milliseconds(200))
            mac.lock.withLock { (mac.touches.input, mac.touches.click, mac.touches.change) = (.now, .now, .now) }
            mac.lock.withLock { mac.apps["Photoshop"]?.launched = .now }
            try await Task.sleep(for: .milliseconds(900))
            mac.switchTo("Photoshop")
        }
        XCTAssertEqual(front, "Photoshop")
        XCTAssertEqual(wentBack, 0)
    }

    /// The same with a click of Wisp's in between. It was starting before that.
    func testNorDoesAClickOfWispsMakeItItsOwn() async throws {
        desk()
        mac.addApp("Photoshop", "com.adobe.Photoshop", window: "Untitled")
        mac.lock.withLock { mac.apps["Photoshop"]?.launched = .now + .milliseconds(100) }
        let (front, _) = try await front(after: "@do click SHARE\n@do wait 2", Self.comes("Photoshop", after: 300))
        XCTAssertEqual(front, "Photoshop")
    }

    /// The very app of the task, and they have asked for it. Nobody has touched a key for that.
    func testTheAppOfTheTaskStaysIfTheyHaveNamedIt() async throws {
        desk()
        let (front, wentBack) = try await front(after: "@do type \"Milk\"", isAskedFor: true, Self.comes("Notes", after: 400))
        XCTAssertEqual(front, "Notes")
        XCTAssertEqual(wentBack, 0)
    }

    // MARK: - What goes back

    /// It may take its time to start, but it began to right after the step.
    func testWhatAStepHasStartedGoesBackAlsoMuchLater() async throws {
        desk()
        mac.addApp("Figma", "com.figma.Desktop", window: "Drawing")
        let (front, wentBack) = try await front(after: "@do click SHARE", Self.comes("Figma", after: 3_000, launched: 100))
        XCTAssertEqual([front, "\(wentBack)"], ["Pages", "1"])
    }

    /// The app that the task works in brings its own window up.
    func testTheAppOfTheTaskGoesBack() async throws {
        desk()
        let (front, _) = try await front(after: "@do type \"Milk\"", Self.comes("Notes", after: 400))
        XCTAssertEqual(front, "Pages")
    }

    /// Also if it is one for calls, or a browser.
    func testAlsoIfThatIsOneForCalls() async throws {
        for (name, id) in [("Slack", "com.tinyspeck.slackmacgap"), ("Safari", "com.apple.Safari")] {
            desk()
            let window = mac.addApp(name, id, window: "Ann")
            mac.putFocus(on: mac.add("AXTextArea", "Message", at: area, in: window))
            mac.bringUp(window.id)
            let (front, _) = try await front(after: "@do type \"Hello\"", Self.comes(name, after: 400))
            XCTAssertEqual(front, "Pages", name)
        }
    }

    /// A link opens the browser. That is as certain as if the task had opened it itself.
    func testABrowserThatALinkHasOpenedGoesBackAtOnce() async throws {
        desk()
        let essay = mac, page = mac.add("AXTextArea", "Search", at: area, in: mac.addApp("Safari", "com.apple.Safari", window: "Recipe"))
        mac.putFocus(on: page)
        let (front, _) = try await front(after: "@do click LINK\n@do wait 2", Self.comes("Safari", after: 200))
        XCTAssertEqual(front, "Pages")
        XCTAssertLessThanOrEqual(essay.value(page).count, 2, "Hardly a letter has gone there")
    }
}

/// Whether something has happened by now.
private final class Flag: @unchecked Sendable {
    private let lock = NSLock()
    private var value = false
    var isOver: Bool {
        get { lock.withLock { value } }
        set { lock.withLock { value = newValue } }
    }
}
