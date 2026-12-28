import WispCanvas
import WispCore
import WispHandsCore
import XCTest
@testable import Wisp

/// Works in the shop that the person looks at.
final class ShopInFront: NotedHands, @unchecked Sendable {
    nonisolated(unsafe) var kind = ElementKind.button
    nonisolated(unsafe) var (app, name) = ("Safari", "Add to cart")
    /// What the window is called from each look on. The last one stays.
    nonisolated(unsafe) var titles = ["Kettles"]
    /// Where on the desktop a step acts, as the list has it: the lower right corner, where no test marks anything.
    static let place = CGPoint(x: 1300, y: 900)

    private var shop: WispHandsCore.FrontApp {
        WispHandsCore.FrontApp(name: app, bundleID: "com.example.\(app)", window: titles[min(max(reads, 1), titles.count) - 1], windowNumber: 7)
    }
    override func read() async throws -> ElementList {
        _ = try await super.read()
        return ElementList(app: shop, elements: [ScreenElement(id: ElementID(1), kind: kind, name: name, frame: CGRect(x: Self.place.x - 50, y: Self.place.y - 10, width: 100, height: 20))])
    }
    override func aim(_ command: HandCommand, on screens: [ScreenFrame]) -> Aim {
        Aim(point: Self.place, label: name, context: ActionContext(app: shop, kind: kind, name: name))
    }
}

/// "Which one is the cheapest? Put it in the cart": Claude marks, explains and acts in one window, all of it written within two seconds, and the voice needs half
/// a minute for the words.
@MainActor
final class SamePageTests: TogetherTestCase {
    private static let marked = "@circle 100 100 80 40 \"Lowest price\"\nThis one is the cheapest of them.\n@circle 600 500 80 40 \"Free shipping\"\nAnd shipping it costs nothing.\n"
    private let hands = ShopInFront()

    private func opened() async throws -> AppState {
        show("Kettles")
        (voice, saysYes) = (patient(0.9), true)
        return try await wisp(hands)
    }

    private func show(_ title: String) {
        desk.withLock { $0 = [DeskWindow(number: 7, process: 100, frame: CGRect(x: 0, y: 0, width: 1512, height: 940), title: title)] }
    }

    /// All labels that could be seen, in their order, until the answer is over.
    private func seen(_ app: AppState) async throws -> [String] {
        var seen: [String] = []
        try await eventually("it is over", within: 20) {
            if let label = self.marks(app).last, seen.last != label { seen += [label] }
            return app.phase == .idle
        }
        return seen
    }

    func testMarksStayAndComeWithTheirWordsWhenAButtonIsPressedOnTheSamePage() async throws {
        let app = try await opened()
        answer(Self.marked + "@do click e1\n@do done \"It is in your cart.\"")
        app.ask("Which one is the cheapest? Put it in the cart")
        let labels = try await seen(app)
        XCTAssertEqual(hands.performed.count, 1)
        XCTAssertEqual(labels, ["Lowest price", "Free shipping"])
        XCTAssertEqual(companion.drawn, 2)
        await app.shutdown()
    }

    /// Claude looks again after a step, and goes on.
    func testTheyStayWhenClaudeLooksAgain() async throws {
        let app = try await opened()
        answer(Self.marked + "@do click e1\n", "@circle 300 300 80 40 \"Cart\"\nNow it is in here.\n@do done \"That was all.\"")
        app.ask("Which one is the cheapest? Put it in the cart")
        let labels = try await seen(app)
        XCTAssertEqual(StubAPI.questions.count, 2)
        XCTAssertEqual(labels, ["Lowest price", "Free shipping", "Cart"])
        await app.shutdown()
    }

    /// "I'll fix the first one", and then two more that they have to do themselves.
    func testWhatIsWrittenAfterTheStepIsMarkedAsWell() async throws {
        let app = try await opened()
        answer("I'll put it in for you.\n@do click e1\n" + Self.marked + "@do done \"It is in your cart.\"")
        app.ask("Which one is the cheapest? Put it in the cart")
        let labels = try await seen(app)
        XCTAssertEqual(labels, ["Lowest price", "Free shipping"])
        await app.shutdown()
    }

    func testATextInAFieldTakesNoneAndReturnInItDoes() async throws {
        for (kind, text, stay) in [(ElementKind.field, "NH48KTR", true), (.field, "NH48KTR\\n", false), (.area, "Hi Anna\\n\\nThe Mill is fine.\\n", true), (.search, "Kettle", false)] {
            StubAPI.reset()
            hands.kind = kind
            let app = try await opened(), before = hands.performed.count
            StubAPI.script([[(Self.marked + "@do type e1 \"\(text)\"\n@do done \"It is there.\"").replacingOccurrences(of: "@do ", with: StepMark.ofThisLaunch.text + " ")]])
            app.ask("What's wrong here? Fix what you can")
            // Return is a step of its own there.
            try await eventually("it was typed") { self.hands.performed.count > before + (kind == .field && !stay ? 1 : 0) }
            if stay { XCTAssertTrue(app.drawings.screens.hasMarks, "\(kind) \(text)") } else { try await eventually("they go: \(kind) \(text)") { !app.drawings.screens.hasMarks } }
            app.cancel()
            await app.shutdown()
        }
    }

    /// Whatever stands in a chat moves up once a message is sent. A draft of several lines moves nothing.
    func testAMessageThatIsSentTakesThemAndADraftDoesNot() async throws {
        for (kind, name, step, stay) in [
            (ElementKind.area, "Message", "type e1 \"Hi Anna\\nFriday works.\"", true), (.area, "Message", "type e1 \"Hi Anna\\nFriday works.\\n\"", false), (.button, "Send", "click e1", false),
        ] {
            StubAPI.reset()
            (hands.kind, hands.app, hands.name) = (kind, "Messages", name)
            let app = try await opened(), before = hands.performed.count
            StubAPI.script([[(Self.marked + "@do \(step)\n@do done \"It is there.\"").replacingOccurrences(of: "@do ", with: StepMark.ofThisLaunch.text + " ")]])
            app.ask("What does she want? Answer her")
            try await eventually("it was done") { self.hands.performed.count > before }
            if stay { XCTAssertTrue(app.drawings.screens.hasMarks, step) } else { try await eventually("they go: \(step)") { !app.drawings.screens.hasMarks } }
            app.cancel()
            await app.shutdown()
        }
    }

    /// A link, a tab, a menu and a key lead elsewhere, and nobody knows where to.
    func testWhatLeadsElsewhereTakesThem() async throws {
        for (kind, step) in [(ElementKind.link, "click e1"), (.tab, "click e1"), (.row, "click e1"), (.button, "key cmd+r"), (.button, "scroll down 3"), (.button, "menu \"File > New\"")] {
            StubAPI.reset()
            hands.kind = kind
            let app = try await opened(), before = hands.performed.count
            StubAPI.script([[(Self.marked + "@do \(step)\n@do done \"It is there.\"").replacingOccurrences(of: "@do ", with: StepMark.ofThisLaunch.text + " ")]])
            app.ask("Which one is the cheapest? Put it in the cart")
            try await eventually("it was done") { self.hands.performed.count > before }
            try await eventually("they go: \(kind) \(step)") { !app.drawings.screens.hasMarks }
            app.cancel()
            await app.shutdown()
        }
    }

    /// The button has led to another page after all: its window is called something else.
    func testTheyGoWhenTheWindowShowsAnotherPage() async throws {
        let app = try await opened()
        answer(Self.marked + "@do click e1\n@do done \"It is in your cart.\"")
        StubAPI.pace = 0.02
        app.ask("Which one is the cheapest? Put it in the cart")
        try await eventually("something is marked") { app.drawings.screens.hasMarks }
        app.drawings.looked(at: try XCTUnwrap(desk.withLock { $0 }))  // as `WindowWatch` does then, and twice a second
        try await eventually("it was clicked, and the first can be seen") { self.hands.performed.count == 1 && !self.marks(app).isEmpty }
        show("Your cart")
        app.drawings.looked(at: try XCTUnwrap(desk.withLock { $0 }))
        XCTAssertEqual(marks(app), [])
        let labels = try await seen(app)
        XCTAssertEqual(labels, [], "and what still waited does not come")
        await app.shutdown()
    }

    func testTheyGoWhenClaudeSeesAnotherPage() async throws {
        hands.titles = ["Kettles", "Your cart"]
        let app = try await opened()
        answer(Self.marked + "@do click e1\n", "@circle 300 300 80 40 \"Cart\"\nNow it is in here.")
        app.ask("Which one is the cheapest? Put it in the cart")
        let labels = try await seen(app)
        XCTAssertEqual(labels.last, "Cart")
        XCTAssertFalse(labels.contains("Free shipping"), "\(labels)")
        await app.shutdown()
    }
}

/// The same without an app: which marks go when something is pressed on the page that they are on.
@MainActor
final class TouchedMarkTests: XCTestCase {
    private static let lines = "@circle 100 100 80 40 \"One\"\nThis is the first.\n@box 600 500 300 200 \"Two\"\nAnd this is the second.\n@point 1200 300 \"Three\"\nHere is the third.\n"
    private var voice = 0, pointed = 0
    private lazy var drawings: Drawings = {
        let drawings = Drawings(displays: { TwoDisplays.all }, pointer: { CGPoint(x: 700, y: 500) })
        drawings.voice = { [unowned self] in voice }
        return drawings
    }()

    private func begin(draws: Double = 0) {
        _ = drawings.begin(question: "What is this?", on: TwoDisplays.pictures(), isDrawing: true)
        drawings.onDraw = { _ in draws }
        drawings.onPoint = { [unowned self] _ in pointed += 1 }
        drawings.looked(at: [DeskWindow(number: 7, process: 100, frame: TwoDisplays.laptop.frame, title: "Kettles")])
        _ = drawings.words(in: Self.lines) + drawings.endReply()
    }

    private var left: [String] { drawings.screens.flatMap { screen in screen.left.sorted().compactMap { screen.marks[$0].shown?.0 } } }
    /// Where something with this place in the picture is on the desktop.
    private func place(_ x: Double, _ y: Double) -> CGRect {
        let scale = TwoDisplays.laptop.frame.width / Double(TwoDisplays.laptopPicture.width)
        return CGRect(center: CGRect(x: x * scale, y: TwoDisplays.laptop.frame.maxY - y * scale, width: 0, height: 0), size: CGSize(width: 90, height: 40))
    }

    func testOnlyWhatIsMarkedOnTheVeryThingGoes() {
        for (touched, rest, waiting) in [(place(140, 120), ["Two"], 2), (place(620, 520), ["One", "Two"], 3), (place(1200, 300), ["One", "Two"], 2), (.null, ["One", "Two"], 3)] {
            begin()
            let before = drawings.answer.queue.waiting.count + (left.count - drawings.screens.flatMap(\.waiting).count)
            XCTAssertEqual(before, 3)
            XCTAssertTrue(drawings.touches(touched, in: 7))
            XCTAssertEqual(left, rest, "\(touched)")
            XCTAssertEqual(drawings.answer.queue.waiting.count + (left.count - drawings.screens.flatMap(\.waiting).count), waiting, "\(touched)")
            drawings.stop()
        }
    }

    /// Nobody knows which window that is, so all of it goes as ever.
    func testWithoutTheWindowsItSaysNo() {
        _ = drawings.begin(question: "What is this?", on: TwoDisplays.pictures(), isDrawing: true)
        XCTAssertFalse(drawings.touches(.null, in: 7))
    }

    private func eventually(_ what: String, _ isDone: () -> Bool) async throws {
        for _ in 0 ..< 200 where !isDone() { try await Task.sleep(for: .milliseconds(20)) }
        XCTAssertTrue(isDone(), what)
    }

    /// A step waits for no stroke, and calls the companion away from none.
    func testThePenIsBusyUntilItsLineIsDrawn() {
        var time = 0.0
        drawings.now = { Date(timeIntervalSinceReferenceDate: time) }
        XCTAssertFalse(drawings.isPenBusy)
        begin(draws: 0.3)
        for _ in 0 ..< 5 { time += 0.04; drawings.tellNext() }
        XCTAssertTrue(drawings.isPenBusy)
        time += 1.5
        XCTAssertFalse(drawings.isPenBusy)
    }

    /// Something has opened above it, and the page is still called the same.
    func testWhatHasMovedOnTheSamePageLosesItsMark() async throws {
        let size = TwoDisplays.laptopPicture, screen = TwoDisplays.laptop.frame
        func picture(_ down: Int) throws -> [CapturedScreen] {
            let context = try XCTUnwrap(CGContext(
                data: nil, width: size.width, height: size.height, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
            ))
            context.setFillColor(.white)
            context.fill(CGRect(x: 0, y: 0, width: size.width, height: size.height))
            context.setFillColor(.black)
            // The upper left stays, and what is further down moves.
            for (row, y) in stride(from: 40, to: 1000, by: 30).enumerated() {
                for x in stride(from: 20, to: 1500, by: 9) where (x / 9 + row * 7) % 5 != 0 {
                    context.fill(CGRect(x: x, y: size.height - y - (y < 300 ? 0 : down), width: 5, height: 9))
                }
            }
            let jpeg = try ScreenCapture.jpeg(from: try XCTUnwrap(context.makeImage()))
            return [CapturedScreen(image: ScreenImage(jpeg: jpeg, label: "", size: size), displayFrame: screen, hasCursor: true)]
        }
        for (down, rest) in [(0, ["One", "Two"]), (14, ["One"])] {
            _ = drawings.begin(question: "What is this?", on: try picture(0), isDrawing: true)
            drawings.looked(at: [DeskWindow(number: 7, process: 100, frame: TwoDisplays.laptop.frame, title: "Kettles")])
            try await eventually("it was looked at") { self.drawings.answer.reading.unseen.isEmpty }
            _ = drawings.words(in: Self.lines) + drawings.endReply()
            XCTAssertTrue(drawings.touches(.null, in: 7))
            drawings.lookAnew(at: try picture(down), isSamePage: true)
            try await eventually("it was looked at again") { self.drawings.answer.reading.unseen.isEmpty }
            XCTAssertEqual(left, rest, "down by \(down)")
            drawings.stop()
        }
    }
}
