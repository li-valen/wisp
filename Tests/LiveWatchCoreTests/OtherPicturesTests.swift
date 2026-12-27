import CoreGraphics
import Foundation
import LiveWatchCore
import LiveWatchFakes
import WispHandsCore
import XCTest

/// The hands or the camera have shown Claude something else under a number than the gate would have. A pixel then has to mean
/// what Claude sees, and nothing older.
@MainActor
final class OtherPicturesTests: XCTestCase {
    private let clock = VirtualClock()
    private let log = CallLog()
    private let (first, second) = (LiveDisplay.madeUp(id: 1), LiveDisplay.madeUp(id: 2, x: 480))
    private lazy var feed = FakeFeed(displays: [first, second])
    private let claude = NotingBrain()
    private let named = PicturePixel(x: 120, y: 90)

    private func parts(_ list: ElementList = ElementList(app: nil, elements: [])) -> LiveParts {
        MadeUpParts.around(feed, listing: FakeListing(log: log, list: list), log: log, clock: clock)
    }

    private func page(scrolledBy rows: Int) -> GrayImage {
        let page = GrayImage.speckled(height: 500)
        return page.cropped(to: PixelRect(x: 0, y: rows, width: 320, height: 200)) ?? page
    }

    private func show(_ gray: GrayImage, on display: LiveDisplay) { feed.show(gray, on: display, at: clock.now) }

    /// One turn goes out with these pictures and screens, as from the hands.
    private func send(
        _ pictures: [HandsPicture], _ screens: [ScreenFrame], from live: LiveParts,
        list: ElementList = ElementList(app: nil, elements: [])
    ) async throws {
        let number = await claude.turns.count + 1
        let look = ScreenLook(pictures: pictures, screens: screens, list: list)
        _ = try await live.brain(claude).reply(to: HandsTurn(number: number, request: "Do it", look: look))
    }

    /// The camera's pictures of these screens. Nobody here knows what they show.
    private func camera(_ screens: [ScreenFrame]) -> [HandsPicture] {
        screens.map { HandsPicture(jpeg: Data("camera \($0.number)".utf8), label: "Screen \($0.number)", screen: $0) }
    }

    /// The screens as the hands know them after a look.
    private func updated(_ screens: [ScreenFrame], from pictures: [HandsPicture]) -> [ScreenFrame] {
        screens.map { screen in pictures.first { $0.screen.number == screen.number }?.screen ?? screen }
    }

    /// A question whose first turn has gone out, and its screens.
    private func asked(
        _ live: LiveParts, memory: PictureMemory, pointer: CGPoint = .zero
    ) async throws -> (LiveQuestion, [ScreenFrame]) {
        show(page(scrolledBy: 0), on: first)
        show(page(scrolledBy: 100), on: second)
        let question = live.question()
        let look = try await question.look(seenAfter: clock.now, pointer: pointer)
        await question.open(with: look, memory: memory)
        let screens = look.pictures.map(\.screen)
        try await send(look.pictures, screens, from: live)
        return (question, screens)
    }

    private func clicked(_ pixel: PicturePixel, on screens: [ScreenFrame], _ live: LiveParts) async throws -> CGPoint? {
        try await live.tools.listing.aim(.click(.pixel(pixel)), on: screens).point
    }

    // MARK: - The camera

    /// The page has scrolled, one live look fails, and the camera takes the picture instead. The feed itself goes on.
    func testAPixelOfTheCamerasPictureIsNotCountedInAnOlderOne() async throws {
        for (memory, standsDown) in [(PictureMemory.forgotten, true), (.kept, true), (.forgotten, false), (.kept, false)] {
            let live = parts()
            let (question, screens) = try await asked(live, memory: memory)
            show(page(scrolledBy: 40), on: first)
            feed.fail(.failed("one picture failed"))
            do {
                _ = try await live.gate.pictures(of: 1)
                XCTFail("it should fail")
            } catch {
                XCTAssertEqual(error as? LiveFeedError, .failed("one picture failed"))
            }
            feed.fail(nil)
            if standsDown { await live.standDown() }
            try await send(camera([screens[0]]), screens, from: live)
            let place = try await clicked(named, on: screens, live)
            XCTAssertEqual(place, screens[0].point(of: named), "nothing has moved since the camera's picture")
            await question.end()
            feed.connect([first, second])
        }
    }

    func testTheFirstPicturesCountAlthoughTheAppHasWrittenOtherLabels() async throws {
        let live = parts()
        show(page(scrolledBy: 0), on: first)
        show(page(scrolledBy: 100), on: second)
        let question = live.question()
        let look = try await question.look(seenAfter: clock.now, pointer: .zero)
        await question.open(with: look, memory: .forgotten)
        let screens = look.pictures.map(\.screen)
        let renamed = look.pictures.map { HandsPicture(jpeg: $0.jpeg, label: "Another label", screen: $0.screen) }
        try await send(renamed, screens, from: live)
        let sent = await claude.turns[0].look.pictures.map(\.label)
        XCTAssertEqual(sent, ["Another label", "Another label"])
        show(page(scrolledBy: 40), on: first)
        let place = try await clicked(named, on: screens, live)
        XCTAssertEqual(place, screens[0].point(of: PicturePixel(x: 120, y: 50)), "moved along")
        await question.end()
    }

    /// The user asks again with the pointer on the other display, while the first answer still ends. The second look fails, so
    /// the camera takes the pictures and calls that display number 1.
    func testANewQuestionInheritsNoNumbers() async throws {
        let live = parts()
        let (old, before) = try await asked(live, memory: .kept)
        show(page(scrolledBy: 0).painting(PixelRect(x: 20, y: 20, width: 20, height: 20), shade: 0), on: first)
        try await send(try await live.gate.pictures(of: 1), before, from: live)
        XCTAssertEqual(live.origins, [3: PartOrigin(screen: 1, x: 0, y: 0)], "marks on a part belong on the whole screen")
        let new = live.question()
        await old.end()
        await live.standDown()
        XCTAssertEqual(live.origins, [:])
        for number in 1...3 {
            let known = await live.gate.picture(number: number)
            XCTAssertNil(known)
        }
        let screens = [second.numbered(1), first.numbered(2)]
        try await send(camera(screens), screens, from: live)
        let place = try await clicked(named, on: screens, live)
        XCTAssertEqual(place, screens[0].point(of: named))
        await new.end()
    }

    // MARK: - Unplugged

    /// Number 1 is gone, and the hands have the other display in its place. The list has to say what the picture says.
    func testTheListNamesPlacesByTheNumberOfThePictureThatShowsThem() async throws {
        let button = ScreenElement(id: ElementID(1), kind: .button, name: "", frame: CGRect(x: 580, y: 90, width: 60, height: 30))
        let list = ElementList(app: nil, elements: [button])
        for memory in [PictureMemory.forgotten, .kept] {
            let live = parts(list)
            var (question, screens) = try await asked(live, memory: memory)
            feed.unplug(1)
            show(page(scrolledBy: 300), on: second)
            let pictures = try await live.gate.pictures(of: 1)
            screens = updated(screens, from: pictures)
            XCTAssertEqual(screens, [second.numbered(1), second.numbered(2)], "the hands go by the number they asked for")
            try await send(pictures, screens, from: live, list: list)
            let turns = await claude.turns
            let turn = try XCTUnwrap(turns.last)
            XCTAssertEqual(turn.look.pictures.map(\.screen.number), [2])
            XCTAssertEqual(turn.look.screens, [second.numbered(2)])
            XCTAssertTrue(HandsPrompt.message(for: turn).contains("e1 button 86,70 s2"), HandsPrompt.message(for: turn))
            let place = try await clicked(PicturePixel(x: 86, y: 70, screen: 2), on: screens, live)
            XCTAssertEqual(place.map(button.frame.contains), true)
            await question.end()
            feed.connect([first, second])
        }
    }

    /// The cable drops for one turn, and the display comes back as Claude has seen it.
    func testADisplayThatIsBackGetsItsNumberBack() async throws {
        let live = parts()
        var (question, screens) = try await asked(live, memory: .kept)
        feed.unplug(1)
        show(page(scrolledBy: 200), on: second)
        var pictures = try await live.gate.pictures(of: 1)
        screens = updated(screens, from: pictures)
        try await send(pictures, screens, from: live)

        feed.connect([first, second])
        show(page(scrolledBy: 0), on: first)
        do {
            _ = try await clicked(named, on: screens, live)
            XCTFail("to the hands that number is still the other display")
        } catch {
            XCTAssertEqual(error as? HandsFailure, .gone)
        }
        // A look that Claude never got does not put it right.
        let thrownAway = try await live.gate.pictures(of: 1)
        XCTAssertEqual(thrownAway.map(\.screen), [first.numbered(1)])
        pictures = try await live.gate.pictures(of: 1)
        XCTAssertEqual(pictures.map(\.screen), [first.numbered(1)], "although it looks the same")
        screens = updated(screens, from: pictures)
        try await send(pictures, screens, from: live)
        let place = try await clicked(named, on: screens, live)
        XCTAssertEqual(place, first.numbered(1).point(of: named))
        let again = try await live.gate.pictures(of: 1)
        XCTAssertTrue(again.isEmpty, "from then on it is as before")
        await question.end()
    }
}
