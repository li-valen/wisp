import CoreGraphics
import Foundation
import LiveWatchCore
import LiveWatchFakes
import WispHandsCore
import WispHandsFakes
import XCTest

/// HANDS.md's reader over an app that a test can scroll. As the real one it goes by the app's own objects, and takes the
/// names of the last list for what an element has to be called.
private final class MadeUpApp: ElementListing, @unchecked Sendable {
    private let lock = NSLock()
    private var elements: [ScreenElement]
    /// The text beside a control. The reader knows those with the same name by it.
    private var beside: [ElementID: String]
    private var known: [ElementID: [String?]] = [:]
    private var count = 0
    private var isBusy = false
    private var onRead: @Sendable () -> Void = {}

    init(_ elements: [ScreenElement], beside: [ElementID: String] = [:]) {
        (self.elements, self.beside) = (elements, beside)
    }

    func say(_ beside: [ElementID: String]) { lock.withLock { self.beside = beside } }

    /// The list, without taking it for what Claude knows.
    func peek() -> ElementList {
        lock.withLock { isBusy ? ElementList(app: nil, elements: [], isCut: true) : ElementList(app: nil, elements: elements) }
    }

    var reads: Int { lock.withLock { count } }
    var whileReading: @Sendable () -> Void {
        get { lock.withLock { onRead } }
        set { lock.withLock { onRead = newValue } }
    }

    func show(_ elements: [ScreenElement], isBusy: Bool = false) {
        lock.withLock { (self.elements, self.isBusy) = (elements, isBusy) }
    }

    func begin() async { lock.withLock { known = [:] } }

    func read() async throws -> ElementList {
        whileReading()
        return lock.withLock {
            count += 1
            guard !isBusy else { return ElementList(app: nil, elements: [], isCut: true) }
            elements.forEach { known[$0.id] = [$0.name, beside[$0.id]] }
            return ElementList(app: nil, elements: elements)
        }
    }

    func aim(_ command: HandCommand, on screens: [ScreenFrame]) async throws -> Aim {
        try lock.withLock {
            let places = try command.elements.map { id in
                guard let element = elements.first(where: { $0.id == id }), known[id] == [element.name, beside[id]] else {
                    throw HandsFailure.gone
                }
                return CGPoint(x: element.frame.midX, y: element.frame.midY)
            }
            return Aim(point: places.first, end: places.dropFirst().first)
        }
    }
}

/// The reader with what MERGE.md adds to it.
private struct PeekingApp: ElementListing, ElementPeeking {
    let app: MadeUpApp

    func begin() async { await app.begin() }
    func read() async throws -> ElementList { try await app.read() }
    func peek() async throws -> ElementList { app.peek() }
    func aim(_ command: HandCommand, on screens: [ScreenFrame]) async throws -> Aim { try await app.aim(command, on: screens) }
}

private extension HandCommand {
    var elements: [ElementID] {
        let targets: [HandTarget?]
        switch self {
        case let .click(target, _): targets = [target]
        case let .drag(from, to): targets = [from, to]
        default: targets = []
        }
        return targets.compactMap { if case let .element(id)? = $0 { id } else { nil } }
    }
}

/// Elements go by HANDS.md's reader. These are the cases in which that would hit another row.
final class ListedElementTests: XCTestCase {
    private let clock = VirtualClock()
    private let feed = FakeFeed()

    private func rows(_ entries: [(Int, String)], from top: Double = 0, kind: ElementKind = .row) -> [ScreenElement] {
        entries.enumerated().map { index, entry in
            ScreenElement(
                id: ElementID(entry.0), kind: kind, name: entry.1,
                frame: CGRect(x: 60, y: 60 + top + Double(index) * 30, width: 240, height: 30)
            )
        }
    }

    private func listing(over app: MadeUpApp) -> TrackedListing {
        TrackedListing(listing: app, sent: FakeSentPictures([]), frames: feed, clock: clock)
    }

    /// What a window shows of a longer page that is scrolled by so many pixels. 20 of them are one row.
    private func view(of page: GrayImage, from top: Int) throws -> GrayImage {
        try XCTUnwrap(page.cropped(to: PixelRect(x: 0, y: top, width: 320, height: 200)))
    }

    private func click(_ number: Int) -> HandCommand { .click(.element(ElementID(number))) }

    private func aim(_ command: HandCommand, _ listing: TrackedListing) async throws -> Aim {
        try await listing.aim(command, on: [LiveDisplay.madeUp().numbered(1)])
    }

    private func assertGone(
        _ command: HandCommand, _ listing: TrackedListing, _ message: String = "", line: UInt = #line
    ) async {
        do {
            _ = try await aim(command, listing)
            XCTFail("should be gone \(message)", line: line)
        } catch {
            XCTAssertEqual(error as? HandsFailure, .gone, message, line: line)
        }
    }

    func testAButtonWithANameOfItsOwnCostsNothing() async throws {
        let app = MadeUpApp(rows([(1, "Anna"), (2, "Send"), (3, "Paul")], kind: .button))
        let listing = listing(over: app)
        _ = try await listing.read()
        app.show(rows([(2, "Send"), (3, "Paul")], kind: .button))
        let aim = try await aim(click(2), listing)
        XCTAssertEqual(aim.point, CGPoint(x: 180, y: 75))
        XCTAssertEqual(app.reads, 1)
    }

    /// The table moves on by one row while Claude writes, and the row of this Monday is used for the next.
    func testARowWithANameOfItsOwnThatIsUsedAgainIsGone() async throws {
        let days = [(1, "Monday"), (2, "Tuesday"), (3, "Wednesday"), (4, "Thursday")]
        for kind in [ElementKind.row, .cell, .link, .item] {
            for hasPictures in [true, false] {
                let app = MadeUpApp(rows(days, kind: kind))
                let listing = listing(over: app)
                let page = GrayImage.speckled(height: 260, seed: kind == .row ? 1 : 2)
                if hasPictures { feed.show(try view(of: page, from: 0), at: clock.now) } else { feed.fail(.failed("none")) }
                _ = try await listing.read()
                if hasPictures { feed.show(try view(of: page, from: 20), at: clock.now) }
                app.show(rows(Array(days.dropFirst()) + [days[0]], kind: kind))
                await assertGone(click(1), listing, "\(kind), pictures: \(hasPictures)")
                let aim = try await aim(click(3), listing)
                XCTAssertEqual(aim.point, CGPoint(x: 180, y: 105))
                feed.fail(nil)
            }
        }
    }

    func testARowThatHasNotMovedCostsNothing() async throws {
        let app = MadeUpApp(rows([(1, "Monday"), (2, "Monday")]))
        let listing = listing(over: app)
        feed.show(.speckled(), at: clock.now)
        _ = try await listing.read()
        _ = try await aim(click(2), listing)
        XCTAssertEqual(app.reads, 1)
    }

    func testARowThatIsSeenToHaveMovedAlongCostsNoSecondLook() async throws {
        let names = [(1, "Anna"), (2, "Monday"), (3, "Monday"), (4, "Paul")]
        let app = MadeUpApp(rows(names, from: 60))
        let listing = listing(over: app)
        let page = GrayImage.speckled(height: 260)
        feed.show(try XCTUnwrap(page.cropped(to: PixelRect(x: 0, y: 0, width: 320, height: 200))), at: clock.now)
        _ = try await listing.read()
        // 60 points are 40 pixels.
        feed.show(try XCTUnwrap(page.cropped(to: PixelRect(x: 0, y: 40, width: 320, height: 200))), at: clock.now)
        app.show(rows(names))
        let aim = try await aim(click(3), listing)
        XCTAssertEqual(aim.point, CGPoint(x: 180, y: 135))
        XCTAssertEqual(app.reads, 1)
    }

    func testWithoutPicturesTheNeighboursDecide() async throws {
        let app = MadeUpApp(rows([(1, "Anna"), (2, "Monday"), (3, "Monday"), (4, "Paul")]))
        let listing = listing(over: app)
        _ = try await listing.read()
        app.show(rows([(2, "Monday"), (3, "Monday"), (4, "Paul"), (5, "Rent")]))
        let aim = try await aim(click(3), listing)
        XCTAssertEqual(aim.point, CGPoint(x: 180, y: 105))
        XCTAssertEqual(app.reads, 2)
    }

    /// The row that was scrolled out at the top comes in again at the bottom, for another "Monday".
    func testARowThatIsUsedForAnotherWithThatNameIsGone() async throws {
        let app = MadeUpApp(rows([(1, "Anna"), (2, "Monday"), (3, "Paul"), (4, "Rent"), (5, "Monday")]))
        let listing = listing(over: app)
        _ = try await listing.read()
        app.show(rows([(4, "Rent"), (5, "Monday"), (1, "Berlin"), (2, "Monday"), (3, "Lunch")]))
        await assertGone(click(2), listing)
        // Now the reader takes Berlin for the name of the first row. Claude still thinks it is Anna.
        await assertGone(click(1), listing, "it has another name than Claude was told")
        await assertGone(.drag(from: .element(ElementID(4)), to: .element(ElementID(1))), listing)
        _ = try await aim(click(4), listing)
        // Once Claude has the new list, it means the new names.
        _ = try await listing.read()
        _ = try await aim(click(1), listing)
    }

    /// Every row stays in its place and only shows another name, as lists on web pages do. All are called the same.
    func testARowWhoseContentWentElsewhereIsGone() async throws {
        let app = MadeUpApp(rows((1...4).map { ($0, "") }))
        let listing = listing(over: app)
        let page = GrayImage.speckled(height: 260)
        feed.show(try XCTUnwrap(page.cropped(to: PixelRect(x: 0, y: 0, width: 320, height: 200))), at: clock.now)
        _ = try await listing.read()
        feed.show(try XCTUnwrap(page.cropped(to: PixelRect(x: 0, y: 40, width: 320, height: 200))), at: clock.now)
        await assertGone(click(4), listing)
    }

    /// Equal rows on a plain page: the picture looks as before, but that does not mean that nothing has moved.
    func testAPictureThatLooksTheSameDoesNotContradictTheReader() async throws {
        let app = MadeUpApp(rows((1...3).map { ($0, "Untitled") }))
        let listing = listing(over: app)
        feed.show(.plain(), at: clock.now)
        _ = try await listing.read()
        app.show(rows((1...3).map { ($0, "Untitled") }, from: 60))
        let aim = try await aim(click(1), listing)
        XCTAssertEqual(aim.point, CGPoint(x: 180, y: 135))
    }

    func testAnAppThatDoesNotAnswerTheSecondLookIsNotHeldAgainstIt() async throws {
        let app = MadeUpApp(rows([(1, "Monday"), (2, "Monday")]))
        let listing = listing(over: app)
        _ = try await listing.read()
        app.show(rows([(1, "Monday"), (2, "Monday")], from: 30), isBusy: true)
        let aim = try await aim(click(2), listing)
        XCTAssertEqual(aim.point, CGPoint(x: 180, y: 135))
    }

    /// A row that Claude saw two lists ago still has to be that row.
    func testAnElementOfAnEarlierListIsComparedWithThatList() async throws {
        let app = MadeUpApp(rows([(1, "Anna"), (2, "Monday"), (3, "Monday"), (4, "Paul")]))
        let listing = listing(over: app)
        _ = try await listing.read()
        app.show(rows([(4, "Paul"), (6, "Rent")]))
        _ = try await listing.read()
        app.show(rows([(1, "Anna"), (2, "Monday"), (3, "Monday"), (4, "Paul")], from: 30))
        let aim = try await aim(click(3), listing)
        XCTAssertEqual(aim.point, CGPoint(x: 180, y: 165))
        app.show(rows([(8, "Berlin"), (3, "Monday"), (9, "Lunch"), (2, "Monday"), (1, "Zoo"), (4, "Rome")]))
        await assertGone(click(3), listing)
    }

    /// The picture is only worth something if it shows what was read.
    func testAPictureFromBeforeAChangeIsNotUsed() async throws {
        let app = MadeUpApp(rows([(1, "Monday"), (2, "Monday")]))
        let page = GrayImage.speckled(height: 260)
        let views = try [0, 40].map { try XCTUnwrap(page.cropped(to: PixelRect(x: 0, y: $0, width: 320, height: 200))) }
        feed.show(views[0], at: clock.now)
        app.whileReading = { [feed, clock] in feed.show(views[1], at: clock.now) }
        let listing = listing(over: app)
        _ = try await listing.read()
        app.whileReading = {}
        feed.show(views[0], at: clock.now)
        _ = try await aim(click(2), listing)
        XCTAssertEqual(app.reads, 2, "no picture says that it has not moved, so the list has to")
    }

    /// A cursor that blinks while the list is read says nothing about a row on the other side of the screen.
    func testABlinkFarAwayLeavesThePictureItsWorth() async throws {
        let app = MadeUpApp(rows([(1, "Monday"), (2, "Monday")]))
        let page = GrayImage.speckled()
        let (far, near) = (PixelRect(x: 300, y: 180, width: 2, height: 16), PixelRect(x: 190, y: 110, width: 2, height: 16))
        for (cursor, reads) in [(far, 1), (near, 3)] {
            feed.show(page, at: clock.now)
            app.whileReading = { [feed, clock] in feed.show(page.painting(cursor, shade: 0), at: clock.now) }
            let listing = listing(over: app)
            _ = try await listing.read()
            app.whileReading = {}
            _ = try await aim(click(2), listing)
            XCTAssertEqual(app.reads, reads, "\(cursor)")
        }
    }

    /// The page writes the next names into the same rows, and a cursor blinked while Claude's list was read.
    func testTheSamePlaceIsNoProofWithoutAPicture() async throws {
        let app = MadeUpApp(rows([(1, "Anna"), (2, "Monday"), (3, "Paul"), (4, "Monday"), (5, "Rent")]))
        let page = GrayImage.speckled()
        feed.show(page, at: clock.now)
        app.whileReading = { [feed, clock] in
            feed.show(page.painting(PixelRect(x: 100, y: 70, width: 2, height: 16), shade: 0), at: clock.now)
        }
        let listing = listing(over: app)
        _ = try await listing.read()
        app.whileReading = {}
        app.show(rows([(1, "Zoe"), (2, "Monday"), (3, "Anna"), (4, "Monday"), (5, "Paul")]))
        await assertGone(click(2), listing)
    }

    /// The stream has broken down. Its last picture shows the list as Claude saw it, and would match itself.
    func testAnOldPictureProvesNothing() async throws {
        let app = MadeUpApp(rows([(1, "Anna"), (2, "Monday"), (3, "Monday"), (4, "Paul")]))
        let listing = listing(over: app)
        feed.show(.speckled(), at: clock.now)
        _ = try await listing.read()
        app.show(rows([(1, "Zoe"), (2, "Monday"), (3, "Monday"), (4, "Anna")]))
        await clock.advance(by: .milliseconds(900))
        await assertGone(click(3), listing)
    }

    /// The pictures show Claude's row two rows further down, and the app is too busy to list anything.
    func testPicturesThatShowTheRowElsewhereAreBelievedWhenTheAppIsBusy() async throws {
        let app = MadeUpApp(rows((1...4).map { ($0, "") }))
        let page = GrayImage.speckled(height: 260)
        let listing = listing(over: app)
        feed.show(try view(of: page, from: 40), at: clock.now)
        _ = try await listing.read()
        feed.show(try view(of: page, from: 0), at: clock.now)
        app.show(rows((1...4).map { ($0, "") }), isBusy: true)
        await assertGone(click(1), listing)
    }

    /// Two "Open" buttons beside a video take a second look, and then a "Delete" that the page uses for another message.
    func testASecondLookDoesNotDisarmTheReader() async throws {
        for canPeek in [true, false] {
            let buttons = rows([(1, "Open"), (2, "Open"), (3, "Delete"), (4, "Delete")], kind: .button)
            let app = MadeUpApp(buttons, beside: [ElementID(3): "Monday", ElementID(4): "Tuesday"])
            let listing = TrackedListing(
                listing: canPeek ? PeekingApp(app: app) : app, sent: FakeSentPictures([]), frames: feed, clock: clock
            )
            _ = try await listing.read()
            app.say([ElementID(3): "Tuesday", ElementID(4): "Wednesday"])
            _ = try await aim(click(1), listing)
            XCTAssertEqual(app.reads, canPeek ? 1 : 2)
            await assertGone(click(4), listing, "it stands beside Wednesday now. Peeks: \(canPeek)")
        }
    }

    func testANewTaskForgetsTheOldLists() async throws {
        let app = MadeUpApp(rows([(1, "Monday"), (2, "Monday")]))
        let listing = listing(over: app)
        _ = try await listing.read()
        await listing.begin()
        await assertGone(click(1), listing)
        XCTAssertEqual(app.reads, 1)
    }

    func testWhatTheReaderRefusesStaysRefused() async throws {
        let app = MadeUpApp(rows([(1, "Monday"), (2, "Monday")]))
        let listing = listing(over: app)
        _ = try await listing.read()
        app.show(rows([(1, "Monday")]))
        await assertGone(click(2), listing)
        XCTAssertEqual(app.reads, 1)
    }
}
