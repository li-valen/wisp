import CoreGraphics
import LiveWatchCore
import LiveWatchFakes
import WispHandsCore
import XCTest

final class TrackedListingTests: XCTestCase {
    private let start = ContinuousClock.now
    private let display = LiveDisplay.madeUp(x: 100, y: 50)
    private let log = CallLog()

    private func page(scrolledBy rows: Int) -> GrayImage {
        let page = GrayImage.speckled(height: 500)
        return page.cropped(to: PixelRect(x: 0, y: rows, width: 320, height: 200)) ?? page
    }

    private func listing(sent: [SentPicture], showing gray: GrayImage?) -> TrackedListing {
        let feed = FakeFeed(displays: [display])
        if let gray { feed.show(gray, on: display, at: start) }
        return TrackedListing(listing: FakeListing(log: log), sent: FakeSentPictures(sent), frames: feed)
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
            feed.show(before, on: display, at: start)
            let reader = FakeListing(log: log, list: list, context: ActionContext(kind: kind, name: name))
            let listing = TrackedListing(listing: reader, sent: FakeSentPictures([whole(before)]), frames: feed)
            _ = try await listing.read()
            feed.show(now, on: display, at: start)
            do {
                _ = try await listing.aim(click, on: [display.numbered(1)])
                XCTAssertFalse(isRefused, name)
            } catch {
                XCTAssertEqual(error as? HandsFailure, .gone)
                XCTAssertTrue(isRefused, name)
            }
        }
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
            let listing = TrackedListing(listing: FakeListing(log: log), sent: FakeSentPictures(sent), frames: feed)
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
            listing: FakeListing(log: log, list: list), sent: FakeSentPictures([]), frames: FakeFeed()
        )
        await listing.begin()
        let read = try await listing.read()
        XCTAssertEqual(read, list)
        // Left out, the hands would no longer notice that another app has come to the front.
        await listing.judges(false)
        let front = await listing.inFront()
        XCTAssertEqual(front, list.app)
        XCTAssertEqual(log.all, ["begin listing", "read", "asks false"])
    }
}
