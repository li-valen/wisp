import CoreGraphics
import LiveWatchCore
import LiveWatchFakes
import WispHandsCore
import XCTest

final class TrackedListingTests: XCTestCase {
    private let clock = VirtualClock()
    private let display = LiveDisplay.madeUp(x: 100, y: 50)
    private let log = CallLog()

    private func page(scrolledBy rows: Int) -> GrayImage {
        let page = GrayImage.speckled(height: 500)
        return page.cropped(to: PixelRect(x: 0, y: rows, width: 320, height: 200)) ?? page
    }

    private func listing(sent: [SentPicture], showing gray: GrayImage?) -> TrackedListing {
        let feed = FakeFeed(displays: [display])
        if let gray { feed.show(gray, on: display, at: clock.now) }
        return TrackedListing(listing: FakeListing(log: log), sent: FakeSentPictures(sent), frames: feed, clock: clock)
    }

    private func whole(_ gray: GrayImage) -> SentPicture {
        SentPicture(screen: display.numbered(1), display: display.id, part: display.bounds, gray: gray)
    }

    private func part(_ part: PixelRect, of gray: GrayImage, number: Int) throws -> SentPicture {
        SentPicture(
            screen: display.numbered(number, showing: part), display: display.id, part: part,
            gray: try XCTUnwrap(gray.cropped(to: part))
        )
    }

    private func pixel(_ x: Double, _ y: Double, _ screen: Int = 1) -> HandTarget {
        .pixel(PicturePixel(x: x, y: y, screen: screen))
    }

    /// What reached the listing underneath.
    private var asked: String? { log.all.last }

    // MARK: - Pixels

    func testAPixelGoesAlongWithWhatItShows() async throws {
        let listing = listing(sent: [whole(page(scrolledBy: 0))], showing: page(scrolledBy: 40))
        let aim = try await listing.aim(.click(pixel(120.7, 90)), on: [display.numbered(1)])
        XCTAssertEqual(aim.point, CGPoint(x: 100 + 120.5 * 1.5, y: 50 + 50.5 * 1.5))
    }

    func testAPixelThatHasNotMovedIsLeftAsItIs() async throws {
        let listing = listing(sent: [whole(page(scrolledBy: 0))], showing: page(scrolledBy: 0))
        let click = HandCommand.click(pixel(120.7, 90), .right)
        _ = try await listing.aim(click, on: [display.numbered(1)])
        XCTAssertEqual(asked, "aim \(click)")
    }

    func testWhatIsLostIsClickedWhereClaudeSaid() async throws {
        let click = HandCommand.click(pixel(120, 90))
        let gone = listing(sent: [whole(page(scrolledBy: 0))], showing: .speckled(seed: 8))
        _ = try await gone.aim(click, on: [display.numbered(1)])
        XCTAssertEqual(asked, "aim \(click)")
        let off = listing(sent: [whole(page(scrolledBy: 0))], showing: nil)
        _ = try await off.aim(click, on: [display.numbered(1)])
        XCTAssertEqual(asked, "aim \(click)", "no frames")
        let unknown = listing(sent: [], showing: page(scrolledBy: 40))
        _ = try await unknown.aim(click, on: [display.numbered(1)])
        XCTAssertEqual(asked, "aim \(click)", "no such picture")
    }

    /// A dialog comes up while Claude writes, and one of its buttons lies where Claude points.
    func testAnotherControlInItsPlaceIsNotClicked() async throws {
        // Pixel 120, 90 is at 280, 185 on the desktop. The row is around the button.
        let list = ElementList(app: nil, elements: [
            ScreenElement(id: ElementID(1), kind: .row, name: "Mail", frame: CGRect(x: 110, y: 160, width: 400, height: 60)),
            ScreenElement(id: ElementID(2), kind: .button, name: "Save (2)", frame: CGRect(x: 250, y: 170, width: 80, height: 30)),
        ])
        let click = HandCommand.click(pixel(120, 90))
        let (before, covered) = (page(scrolledBy: 0), GrayImage.speckled(seed: 8))
        for (kind, name, now, isRefused) in [
            (ElementKind.button, "Restart", covered, true), (.link, "Save (2)", covered, true),
            (.button, "Save (3)", covered, false), (.button, "", covered, false), (nil, "Restart", covered, false),
            (.button, "Restart", before, false),
        ] {
            let feed = FakeFeed(displays: [display])
            feed.show(before, on: display, at: clock.now)
            let reader = FakeListing(log: log, list: list, context: ActionContext(kind: kind, name: name))
            let listing = TrackedListing(listing: reader, sent: FakeSentPictures([whole(before)]), frames: feed, clock: clock)
            _ = try await listing.read()
            feed.show(now, on: display, at: clock.now)
            do {
                _ = try await listing.aim(click, on: [display.numbered(1)])
                XCTAssertFalse(isRefused, name)
            } catch {
                XCTAssertEqual(error as? HandsFailure, .gone)
                XCTAssertTrue(isRefused, name)
            }
        }
    }

    /// Something else lies over the window, and the pictures of the display show that. The reader looks into the window itself.
    func testBehindItGoesToTheListingAndAnotherControlIsStillRefused() async throws {
        let list = ElementList(app: nil, elements: [control(.button, "Save", CGRect(x: 250, y: 170, width: 80, height: 30))])
        let click = HandCommand.click(pixel(120, 90)), pages = GrayImage.speckled(seed: 8)
        for (name, isRefused) in [("Save", false), ("Restart", true)] {
            let feed = FakeFeed(displays: [display])
            feed.show(pages, on: display, at: clock.now)
            let reader = FakeListing(log: log, list: list, context: ActionContext(kind: .button, name: name), sight: .behind)
            let listing = TrackedListing(listing: reader, sent: FakeSentPictures([whole(page(scrolledBy: 0))]), frames: feed, clock: clock)
            _ = try await listing.read()
            do {
                _ = try await listing.aim(click, on: [display.numbered(1)])
                XCTAssertFalse(isRefused, name)
                XCTAssertEqual(asked, "aim \(click)")
            } catch {
                XCTAssertEqual(error as? HandsFailure, .gone)
                XCTAssertTrue(isRefused, name)
            }
        }
        // A row counts as looked at, whatever the pictures show in its place.
        let rows = FakeListing(log: log, list: ElementList(app: nil, elements: [control(.row, "Monday", CGRect(x: 110, y: 160, width: 400, height: 60))]), sight: .behind)
        let feed = FakeFeed(displays: [display]), tracked = TrackedListing(listing: rows, sent: FakeSentPictures([]), frames: feed, clock: clock)
        feed.show(pages, on: display, at: clock.now)
        _ = try await tracked.read()
        let before = log.all.filter { $0 == "read" }.count
        _ = try await tracked.aim(.click(.element(ElementID(1))), on: [display.numbered(1)])
        XCTAssertEqual(log.all.filter { $0 == "read" }.count, before, "nothing is read a second time")
    }

    private func control(_ kind: ElementKind, _ name: String, _ frame: CGRect) -> ScreenElement {
        ScreenElement(id: ElementID(1), kind: kind, name: name, frame: frame)
    }

    /// Claude's list, a pixel on one of its controls, and what lies there now.
    private func assertRefused(
        _ isRefused: Bool, _ command: HandCommand, was before: GrayImage, _ control: ScreenElement, is now: GrayImage,
        _ context: ActionContext, _ message: String = "", line: UInt = #line
    ) async throws {
        let feed = FakeFeed(displays: [display])
        feed.show(before, on: display, at: clock.now)
        let reader = FakeListing(log: log, list: ElementList(app: nil, elements: [control]), context: context)
        let listing = TrackedListing(listing: reader, sent: FakeSentPictures([whole(before)]), frames: feed, clock: clock)
        _ = try await listing.read()
        feed.show(now, on: display, at: clock.now)
        do {
            _ = try await listing.aim(command, on: [display.numbered(1)])
            XCTAssertFalse(isRefused, message, line: line)
        } catch {
            XCTAssertEqual(error as? HandsFailure, .gone, message, line: line)
            XCTAssertTrue(isRefused, message, line: line)
        }
    }

    /// Claude clicks an empty spot of a high row, and an empty spot of a dialog's button comes to lie there. White is white.
    func testAPlainSpotIsNotTakenForTheSameThing() async throws {
        // 94 pixels high, so it is not looked for as a whole.
        let row = control(.row, "Order from Anna", CGRect(x: 100, y: 95, width: 480, height: 141))
        let page = GrayImage.speckled().painting(PixelRect(x: 60, y: 40, width: 200, height: 80), shade: 255)
        let dialog = GrayImage.speckled(seed: 6).painting(PixelRect(x: 70, y: 50, width: 180, height: 70), shade: 255)
        let click = HandCommand.click(pixel(150, 80))
        try await assertRefused(true, click, was: page, row, is: dialog, ActionContext(kind: .button, name: "Delete all"))
        try await assertRefused(false, click, was: page, row, is: dialog, ActionContext(kind: .row, name: "Order from Anna"))
        try await assertRefused(
            false, click, was: page, row, is: page, ActionContext(kind: .button, name: "Delete all"), "the picture shows the row"
        )
    }

    /// The spot Claude points at has a picture, and the dialog that comes up has the same one there.
    func testTheSameLookWithOtherSurroundingsIsNotEnough() async throws {
        let row = control(.row, "Order from Anna", CGRect(x: 100, y: 95, width: 480, height: 141))
        let page = GrayImage.speckled()
        let icon = PixelRect(x: 120, y: 60, width: 60, height: 40)
        let dialog = GrayImage.speckled(seed: 6).pasting(try XCTUnwrap(page.cropped(to: icon)), x: icon.x, y: icon.y)
        let click = HandCommand.click(pixel(150, 80))
        try await assertRefused(true, click, was: page, row, is: dialog, ActionContext(kind: .button, name: "Delete all"))
        try await assertRefused(false, click, was: page, row, is: dialog, ActionContext(kind: .row, name: "Order from Anna"))
    }

    /// The first scroll brings another row to the place where the second one scrolls.
    func testAScrollDoesNotMindWhatLiesThere() async throws {
        let row = control(.row, "Anna", CGRect(x: 250, y: 170, width: 80, height: 30))
        let scroll = HandCommand.scroll(.down, at: pixel(120, 90))
        try await assertRefused(
            false, scroll, was: .speckled(), row, is: .speckled(seed: 8), ActionContext(kind: .row, name: "Paul")
        )
    }

    /// The row "Archive" went away while Claude wrote, and "Trash" moved into its place.
    func testTheEndOfADragIsCheckedToo() async throws {
        let archive = control(.row, "Archive", CGRect(x: 160, y: 200, width: 60, height: 30))
        let trash = ActionContext(kind: .row, name: "Trash")
        let page = GrayImage.speckled()
        let other = page.painting(PixelRect(x: 40, y: 100, width: 40, height: 20), shade: 128)
        let drag = HandCommand.drag(from: pixel(250, 40), to: pixel(60, 110))
        try await assertRefused(true, drag, was: page, archive, is: other, trash)
        XCTAssertEqual(log.all.last, "aim \(HandCommand.scroll(.down, at: pixel(60, 110)))", "only looked at")
        try await assertRefused(false, drag, was: page, archive, is: other, ActionContext(kind: .row, name: "Archive"))
        try await assertRefused(false, drag, was: page, archive, is: page, trash, "the picture shows that it is there")
    }

    /// The invoice is archived meanwhile, and the next one moves up.
    func testTheNextInvoiceIsNotTheSame() async throws {
        let invoice = control(.row, "Invoice 1041", CGRect(x: 160, y: 170, width: 240, height: 30))
        let (page, other) = (GrayImage.speckled(), GrayImage.speckled(seed: 6))
        let click = HandCommand.click(pixel(120, 90))
        try await assertRefused(true, click, was: page, invoice, is: other, ActionContext(kind: .row, name: "Invoice 1042"))
        try await assertRefused(false, click, was: page, invoice, is: other, ActionContext(kind: .row, name: "Invoice 1041"))
    }

    /// The stream broke down, so its last picture shows the button although a dialog lies on it now.
    func testAnOldPictureDoesNotSayThatNothingHasMoved() async throws {
        let save = control(.button, "Save", CGRect(x: 250, y: 170, width: 80, height: 30))
        let feed = FakeFeed(displays: [display])
        let page = page(scrolledBy: 0)
        feed.show(page, on: display, at: clock.now)
        let reader = FakeListing(
            log: log, list: ElementList(app: nil, elements: [save]), context: ActionContext(kind: .button, name: "Restart")
        )
        let listing = TrackedListing(listing: reader, sent: FakeSentPictures([whole(page)]), frames: feed, clock: clock)
        _ = try await listing.read()
        let click = HandCommand.click(pixel(120, 90))
        await clock.advance(by: WatchTiming.present)
        _ = try await listing.aim(click, on: [display.numbered(1)])
        await clock.advance(by: .milliseconds(900))
        do {
            _ = try await listing.aim(click, on: [display.numbered(1)])
            XCTFail("nobody knows what is there, but the reader does")
        } catch {
            XCTAssertEqual(error as? HandsFailure, .gone)
        }
    }

    /// The hands were shown another display under this number. Passed on, the pixel would be one of that.
    func testAPixelWhoseDisplayTheHandsDoNotHaveIsNotClicked() async throws {
        let listing = listing(sent: [whole(page(scrolledBy: 0))], showing: page(scrolledBy: 0))
        do {
            let other = LiveDisplay.madeUp(id: 7, x: 800)
            _ = try await listing.aim(.click(pixel(120, 90)), on: [other.numbered(1), other.numbered(2)])
            XCTFail("that is another display")
        } catch {
            XCTAssertEqual(error as? HandsFailure, .gone)
        }
        XCTAssertEqual(log.all, [])
    }

    func testAPixelOfAPartIsAlwaysRewritten() async throws {
        let area = PixelRect(x: 40, y: 60, width: 200, height: 120)
        let sent = [whole(page(scrolledBy: 0)), try part(area, of: page(scrolledBy: 0), number: 3)]
        for (scrolled, y) in [(0, 110.0), (30, 80), (600, 110)] {
            let new = scrolled < 500 ? page(scrolledBy: scrolled) : .speckled(seed: 8)
            let listing = listing(sent: sent, showing: new)
            _ = try await listing.aim(.click(pixel(80, 50, 3)), on: [display.numbered(1)])
            XCTAssertEqual(asked, "aim \(HandCommand.click(pixel(120, y)))", "scrolled by \(scrolled)")
        }
        // Moved out of the part, which does not matter.
        let listing = listing(sent: sent, showing: page(scrolledBy: 90))
        _ = try await listing.aim(.click(pixel(80, 50, 3)), on: [display.numbered(1)])
        XCTAssertEqual(asked, "aim \(HandCommand.click(pixel(120, 20)))")
        // Without a feed it is still the place Claude named.
        let off = self.listing(sent: sent, showing: nil)
        _ = try await off.aim(.click(pixel(80, 50, 3)), on: [display.numbered(1)])
        XCTAssertEqual(asked, "aim \(HandCommand.click(pixel(120, 110)))")
    }

    func testAPixelOutsideThePictureStaysOutside() async throws {
        let listing = listing(sent: [whole(page(scrolledBy: 0))], showing: page(scrolledBy: 40))
        do {
            _ = try await listing.aim(.click(pixel(900, 90)), on: [display.numbered(1)])
            XCTFail("outside the picture")
        } catch {
            XCTAssertEqual(error as? HandsFailure, .offScreen)
        }
    }

    func testBothEndsOfADragAndEveryOtherTargetAreFollowed() async throws {
        let listing = listing(sent: [whole(page(scrolledBy: 0))], showing: page(scrolledBy: 40))
        let screens = [display.numbered(1)]
        let steps: [(HandCommand, HandCommand)] = [
            (.drag(from: pixel(80, 90), to: pixel(200, 150)), .drag(from: pixel(80, 50), to: pixel(200, 110))),
            (.type(text: "a\n", into: pixel(80, 90)), .type(text: "a\n", into: pixel(80, 50))),
            (.scroll(.up, steps: 3, at: pixel(80, 90)), .scroll(.up, steps: 3, at: pixel(80, 50))),
            (.scroll(.down, steps: 2), .scroll(.down, steps: 2)),
            (.type(text: "b"), .type(text: "b")),
            (.menu(["File", "Save"]), .menu(["File", "Save"])),
        ]
        for (step, expected) in steps {
            _ = try await listing.aim(step, on: screens)
            XCTAssertEqual(asked, "aim \(expected)")
        }
    }

    /// macOS moves a click that lies on no display to the nearest edge, where a hot corner or the Dock may be.
    func testADisplayThatIsGoneOrLiesElsewhereNowIsNotClicked() async throws {
        let area = PixelRect(x: 40, y: 60, width: 200, height: 120)
        let sent = [whole(page(scrolledBy: 0)), try part(area, of: page(scrolledBy: 0), number: 3)]
        let other = LiveDisplay.madeUp(id: 7)
        let wider = LiveDisplay(id: display.id, pixelWidth: 400, pixelHeight: 200, frame: display.frame)
        for now in [[other], [.madeUp(x: 160, y: 50)], [other, wider]] {
            let feed = FakeFeed(displays: now)
            let listing = TrackedListing(listing: FakeListing(log: log), sent: FakeSentPictures(sent), frames: feed, clock: clock)
            for screen in [1, 3] {
                do {
                    _ = try await listing.aim(.click(pixel(80, 50, screen)), on: [display.numbered(1)])
                    XCTFail("clicked on screen \(screen) with \(now)")
                } catch {
                    XCTAssertEqual(error as? HandsFailure, .gone)
                }
            }
        }
        XCTAssertEqual(log.all, [], "nothing got as far as the reader")
    }

    func testTheRestIsPassedOn() async throws {
        let list = ElementList(app: FrontApp(name: "Notes", bundleID: "com.apple.Notes"), elements: [], isCut: true)
        let listing = TrackedListing(
            listing: FakeListing(log: log, list: list, sight: .behind), sent: FakeSentPictures([]), frames: FakeFeed()
        )
        await listing.begin()
        let read = try await listing.read()
        XCTAssertEqual(read, list)
        // Left out, the hands would no longer notice that another app has come to the front.
        await listing.judges(false)
        // And Slack would keep the names of its buttons to itself.
        await listing.taskBegins()
        let front = await listing.inFront()
        XCTAssertEqual(front, list.app)
        // Or the task would work in whatever the person has in front.
        await listing.work(in: list.app)
        let (place, sight) = (await listing.workplace(), await listing.sight())
        XCTAssertEqual([place?.name, "\(sight)"], ["Workplace", "behind"])
        // The stand-in answers what nobody would who has not asked it.
        let rest = (await listing.hasVisited(since: .now), await listing.isUsed(), await listing.canBeSeen())
        XCTAssertTrue(rest == (true, true, false), "\(rest)")
        // Or the task would move into the person's own window of the same app.
        let (named, lately) = (await listing.namedWindow(), await listing.lastSight())
        XCTAssertEqual([named.map(String.init), "\(lately)"], ["4711", "behind"])
        XCTAssertEqual(log.all, ["begin listing", "read", "asks false", "task begins", "work in Notes"])
    }
}
