import LiveWatchCore
import LiveWatchFakes
import XCTest

final class PatchFinderTests: XCTestCase {
    private let button = PixelRect(x: 96, y: 80, width: 48, height: 24)

    /// A page of speckles that is scrolled up, with more of the same page coming in at the bottom.
    private func scrolled(by rows: Int, seed: Int = 1) -> GrayImage {
        let page = GrayImage.speckled(height: 500, seed: seed)
        return page.cropped(to: PixelRect(x: 0, y: rows, width: 320, height: 200)) ?? page
    }

    // MARK: - Still there

    func testWhatHasNotChangedIsWhereItWas() {
        let page = scrolled(by: 0)
        XCTAssertEqual(PatchFinder.find(button, of: page, in: page), .found(right: 0, down: 0))
        XCTAssertEqual(PatchFinder.find(button, of: .plain(), in: .plain()), .found(right: 0, down: 0), "plain, but unchanged")
        let stripes = GrayImage.madeUp(width: 320, height: 200) { _, y in y % 20 < 4 ? 40 : 230 }
        XCTAssertEqual(PatchFinder.find(button, of: stripes, in: stripes), .found(right: 0, down: 0), "repeated, but unchanged")
    }

    func testAChangeElsewhereDoesNotMatter() {
        let page = scrolled(by: 0)
        let below = page.painting(PixelRect(x: 0, y: 104, width: 320, height: 96), shade: 200)
        XCTAssertEqual(PatchFinder.find(button, of: page, in: below), .found(right: 0, down: 0))
        // Everything around it is new, as when a page is replaced under a button that stays.
        let around = scrolled(by: 0, seed: 7).pasting(page.cropped(to: button) ?? page, x: button.x, y: button.y)
        XCTAssertEqual(PatchFinder.find(button, of: page, in: around), .found(right: 0, down: 0))
    }

    func testNoiseIsNoChange() {
        let page = scrolled(by: 0)
        let noisy = GrayImage.madeUp(width: 320, height: 200) { x, y in
            let noise = (x * 7 + y * 13) % 9 - 4
            return UInt8(min(max(Int(page[x, y]) + noise, 0), 255))
        }
        XCTAssertEqual(PatchFinder.find(button, of: page, in: noisy), .found(right: 0, down: 0))
        XCTAssertEqual(PatchFinder.find(button, of: scrolled(by: 40), in: noisy), .found(right: 0, down: 40))
    }

    // MARK: - Moved

    func testAScrolledPageTakesTheThingAlong() {
        for rows in [1, 2, 7, 33, 79] {
            XCTAssertEqual(
                PatchFinder.find(button, of: scrolled(by: 0), in: scrolled(by: rows)), .found(right: 0, down: -rows)
            )
            XCTAssertEqual(
                PatchFinder.find(button, of: scrolled(by: rows), in: scrolled(by: 0)), .found(right: 0, down: rows)
            )
        }
    }

    func testAMovedWindowTakesTheThingAlong() {
        let window = PixelRect(x: 40, y: 40, width: 160, height: 100)
        let before = GrayImage.plain().pasting(.speckled(width: 160, height: 100), x: 40, y: 40)
        let after = before.moving(window, right: 90, down: 37)
        XCTAssertEqual(PatchFinder.find(button, of: before, in: after), .found(right: 90, down: 37))
    }

    func testAThingWithNothingAroundItIsFoundIfThereIsOnlyOne() {
        // Its own edge is plain as well.
        let icon = GrayImage.speckled(width: 36, height: 12)
        let page = { (places: [(Int, Int)]) in
            places.reduce(GrayImage.plain()) { $0.pasting(icon, x: $1.0 + 6, y: $1.1 + 6) }
        }
        let before = page([(96, 80)])
        XCTAssertEqual(PatchFinder.find(button, of: before, in: page([(156, 30)])), .found(right: 60, down: -50))
        XCTAssertEqual(
            PatchFinder.find(button, of: before, in: page([(156, 30), (10, 174)])), .lost, "nothing tells them apart"
        )
        XCTAssertEqual(
            PatchFinder.find(button, of: page([(96, 80), (10, 174)]), in: page([(156, 30)])), .lost,
            "there were two, so this may be the other one"
        )
        let dot = GrayImage.plain().painting(PixelRect(x: 106, y: 90, width: 3, height: 3), shade: 40)
        let moved = GrayImage.plain().painting(PixelRect(x: 156, y: 50, width: 3, height: 3), shade: 40)
        XCTAssertEqual(PatchFinder.find(button, of: dot, in: moved), .lost, "a dot is not enough")
    }

    /// The page went on by itself, to another one with the same button and a lot of text around it.
    func testTheSameButtonOnAnotherPageIsNotIt() {
        let next = GrayImage.speckled(width: 36, height: 12)
        let before = GrayImage.plain().pasting(next, x: 102, y: 86)
        let page = GrayImage.speckled(seed: 4).painting(PixelRect(x: 146, y: 26, width: 60, height: 30), shade: 230)
        XCTAssertEqual(PatchFinder.find(button, of: before, in: page.pasting(next, x: 162, y: 36)), .lost)
    }

    /// White in the row that was meant, and white in the dialog that lies on it.
    func testAPlainSpotIsLostWhenEverythingAroundItIsAnother() {
        let spot = button.padded(by: 8)
        let page = GrayImage.speckled().painting(spot, shade: 230)
        XCTAssertEqual(PatchFinder.find(button, of: page, in: page), .found(right: 0, down: 0))
        XCTAssertEqual(PatchFinder.find(button, of: page, in: GrayImage.speckled(seed: 4).painting(spot, shade: 230)), .lost)
        XCTAssertEqual(PatchFinder.find(button, of: .plain(), in: GrayImage.speckled().painting(spot, shade: 230)), .lost)
    }

    func testOneOfTwoEqualPanelsIsLostWhenOnlyOneIsLeft() {
        let panel = GrayImage.speckled(width: 200, height: 40)
        let before = GrayImage.plain().pasting(panel, x: 60, y: 10).pasting(panel, x: 60, y: 150)
        let thing = PixelRect(x: 120, y: 18, width: 48, height: 24)
        let after = GrayImage.plain().pasting(panel, x: 60, y: 85)
        XCTAssertEqual(PatchFinder.find(thing, of: before, in: after), .lost)
        XCTAssertEqual(
            PatchFinder.find(thing, of: GrayImage.plain().pasting(panel, x: 60, y: 10), in: after), .found(right: 0, down: 75)
        )
    }

    func testALargeThingIsFoundButHasToFitEverywhere() {
        let chart = PixelRect(x: 20, y: 60, width: 280, height: 120)
        let (before, after) = (scrolled(by: 0), scrolled(by: 30))
        XCTAssertEqual(PatchFinder.find(chart, of: before, in: after), .found(right: 0, down: -30))
        // Smaller than one cell, in three neighbouring ones.
        for x in [21, 29, 37] {
            let hole = PixelRect(x: x, y: 32, width: 6, height: 6)
            let holed = GrayImage.madeUp(width: 320, height: 200) { after[$0, $1] ^ (hole.contains(x: $0, y: $1) ? 128 : 0) }
            XCTAssertEqual(PatchFinder.find(chart, of: before, in: holed), .lost)
        }
    }

    func testWhatIsNearTheEdgeOfThePictureIsJudgedByWhatCanBeSeen() {
        // Half of what was around it is out of the picture now.
        let low = PixelRect(x: 96, y: 170, width: 48, height: 24)
        XCTAssertEqual(PatchFinder.find(low, of: scrolled(by: 0), in: scrolled(by: 165)), .found(right: 0, down: -165))
    }

    // MARK: - Not to be guessed

    func testWhatIsGoneOrCoveredIsLost() {
        let page = scrolled(by: 0)
        XCTAssertEqual(PatchFinder.find(button, of: page, in: scrolled(by: 0, seed: 9)), .lost)
        XCTAssertEqual(PatchFinder.find(button, of: page, in: scrolled(by: 100)), .lost, "scrolled out")
        let corner = PixelRect(x: button.x, y: button.y, width: 16, height: 16)
        XCTAssertEqual(PatchFinder.find(button, of: page, in: page.painting(corner, shade: 230)), .lost, "partly covered")
    }

    func testAPlainAreaThatChangedIsLost() {
        let before = GrayImage.speckled().painting(button.padded(by: 8), shade: 230)
        XCTAssertEqual(PatchFinder.find(button, of: before, in: before.painting(button, shade: 60)), .lost)
        let after = before.moving(button.padded(by: 8), right: 100, down: 30, leaving: 90)
        XCTAssertEqual(PatchFinder.find(button, of: before, in: after), .lost, "it could be any plain place")
    }

    /// The buttons that show up on the row under the mouse: the same picture, but for another row.
    func testAThingThatMovedAloneOverAPageIsLost() {
        let page = scrolled(by: 0)
        let tools = GrayImage.speckled(width: 48, height: 24, seed: 5)
        let before = page.pasting(tools, x: button.x, y: button.y)
        let after = page.pasting(tools, x: button.x, y: button.y + 60)
        XCTAssertEqual(PatchFinder.find(button, of: before, in: after), .lost)
    }

    func testTheSameButtonOfAnotherRowIsNotIt() {
        let reply = GrayImage.speckled(width: 48, height: 24, seed: 5)
        let before = scrolled(by: 0).pasting(reply, x: button.x, y: button.y)
        // The first is scrolled out, and another one has come in.
        let after = scrolled(by: 200).pasting(reply, x: button.x, y: button.y + 32)
        XCTAssertEqual(PatchFinder.find(button, of: before, in: after), .lost)
    }

    func testWhatIsAroundTellsEqualButtonsApart() {
        let reply = GrayImage.speckled(width: 48, height: 24, seed: 5)
        let page = [20, 90, 160, 230].reduce(GrayImage.speckled(height: 500)) { $0.pasting(reply, x: 96, y: $1) }
        let view = { (rows: Int) in page.cropped(to: PixelRect(x: 0, y: rows, width: 320, height: 200)) ?? page }
        let second = PixelRect(x: 96, y: 90, width: 48, height: 24)
        XCTAssertEqual(PatchFinder.find(second, of: view(0), in: view(50)), .found(right: 0, down: -50))
        // By one row exactly: another one is where it was.
        XCTAssertEqual(PatchFinder.find(second, of: view(0), in: view(70)), .found(right: 0, down: -70))
    }

    func testAPatternThatRepeatsEverywhereIsLost() {
        let grid = { (shift: Int) in
            GrayImage.madeUp(width: 320, height: 200) { x, y in x % 40 < 2 || (y + shift) % 24 < 2 ? 90 : 240 }
        }
        XCTAssertEqual(PatchFinder.find(button, of: grid(0), in: grid(7)), .lost)
        let wide = PixelRect(x: 10, y: 40, width: 300, height: 100)
        XCTAssertEqual(PatchFinder.find(wide, of: grid(0), in: grid(7)), .lost)
    }

    func testNothingToFindIsLost() {
        let page = scrolled(by: 0)
        XCTAssertEqual(PatchFinder.find(PixelRect(x: 0, y: 0, width: 0, height: 9), of: page, in: page), .lost)
        XCTAssertEqual(PatchFinder.find(PixelRect(x: 400, y: 0, width: 9, height: 9), of: page, in: page), .lost)
        XCTAssertEqual(PatchFinder.find(button, of: page, in: .speckled(width: 319)), .lost, "another size")
        let tiny = GrayImage.plain(width: 2, height: 2)
        XCTAssertEqual(PatchFinder.find(tiny.bounds, of: tiny, in: tiny), .lost, "too small to say")
    }

    func testThingsAtTheEdgeAreFoundToo() {
        let page = scrolled(by: 0)
        let corner = PixelRect(x: -10, y: -10, width: 60, height: 40)
        XCTAssertEqual(PatchFinder.find(corner, of: page, in: page), .found(right: 0, down: 0))
        XCTAssertEqual(PatchFinder.find(corner, of: scrolled(by: 25), in: page), .found(right: 0, down: 25))
    }

    // MARK: - Real letters

    private func rows(_ names: [String], notes: [String]? = nil) -> [MadeUpPage.Row] {
        names.enumerated().map { MadeUpPage.Row(name: $1, note: notes?[$0] ?? "") }
    }

    func testTextIsFoundAfterScrollingByAPartOfAPixel() throws {
        let names = ["Monday", "Budget", "Anna", "Paul", "Invoice", "Draft", "Plan", "Berlin", "Notes", "Travel", "Lunch"]
        // How macOS scales the pictures is not known, so once with a rough way as well.
        for (background, ink, isRough) in [(1.0, 0.1, false), (0.12, 0.9, true), (1.0, 0.62, false)] {
            var page = MadeUpPage(rows: rows(names), background: background, ink: ink, isRough: isRough)
            page.scroll = 60
            let (before, thing) = (try page.picture(), try XCTUnwrap(page.name(ofRow: 5)))
            for scroll in [61, 62, 63, 71, 80, 97, 100, 143] {
                page.scroll = scroll
                let exact = -Double(scroll - 60) * MadeUpPage.scale
                guard case let .found(right, down) = PatchFinder.find(thing, of: before, in: try page.picture()) else {
                    XCTFail("lost after \(scroll - 60) at ink \(ink)")
                    continue
                }
                XCTAssertEqual(right, 0)
                XCTAssertEqual(Double(down), exact, accuracy: 0.8, "\(scroll - 60) at ink \(ink)")
            }
        }
    }

    func testAFixedSidebarDoesNotHoldTheListBack() throws {
        let names = ["Monday", "Budget", "Anna", "Paul", "Invoice", "Draft", "Plan", "Berlin", "Notes"]
        var page = MadeUpPage(rows: rows(names), sidebar: ["Inbox", "Sent", "Drafts", "Trash", "Spam", "Archive", "All"])
        let (before, thing) = (try page.picture(), try XCTUnwrap(page.name(ofRow: 4)))
        page.scroll = 72
        XCTAssertEqual(PatchFinder.find(thing, of: before, in: try page.picture()), .found(right: 0, down: -38))
        let folder = PixelRect(x: 4, y: 52, width: 48, height: 20)
        XCTAssertEqual(PatchFinder.find(folder, of: before, in: try page.picture()), .found(right: 0, down: 0))
    }

    /// The hard one: many rows have the same name, and the list scrolls, gets a new row or is sorted. It may say "lost" as
    /// often as it likes, but whatever it finds has to be the very row.
    func testRowsWithEqualNamesAreNeverMixedUp() throws {
        var chance = MadeUpChance(state: 11)
        var (found, asked) = (0, 0)
        for round in 0..<60 {
            let list = (0..<14).map { index in
                MadeUpPage.Row(
                    name: ["Monday", "Invoice", "Untitled"].randomElement(using: &chance) ?? "",
                    note: ["PDF", "2 KB", "Paul", "\(index)", "Folder"].randomElement(using: &chance) ?? ""
                )
            }
            let old = MadeUpPage(rows: list, scroll: Int.random(in: 0...160, using: &chance))
            let visible = (0..<14).filter { old.name(ofRow: $0) != nil }
            let row = try XCTUnwrap(visible.randomElement(using: &chance))
            let (new, now) = changed(old, round: round, following: row, &chance)
            let thing = try XCTUnwrap(old.name(ofRow: row))
            guard case let .found(right, down) = PatchFinder.find(thing, of: try old.picture(), in: try new.picture()) else {
                continue
            }
            asked += 1
            let height = MadeUpPage.rowHeight
            let exact = Double((now - row) * height - new.scroll + old.scroll) * MadeUpPage.scale
            // Rows that look the same with the same rows around them are the same to anyone who looks.
            let isUnchanged = (right, down) == (0, 0)
            XCTAssertTrue(right == 0 && abs(Double(down) - exact) < 1 || isUnchanged, "round \(round): \(down), not \(exact)")
            if abs(Double(down) - exact) < 1 { found += 1 }
        }
        XCTAssertGreaterThan(asked, 15)
        XCTAssertGreaterThan(found, 15, "it has to be of some use as well")
    }

    /// Scrolled, with a new row at the top, or sorted, by turns. Returns where the row is now.
    private func changed(
        _ page: MadeUpPage, round: Int, following row: Int, _ chance: inout MadeUpChance
    ) -> (page: MadeUpPage, row: Int) {
        var rows = page.rows
        var now = row
        switch round % 3 {
        case 0: break
        case 1:
            rows.insert(MadeUpPage.Row(name: "Monday", note: "new"), at: 0)
            now += 1
        default:
            let order = rows.indices.shuffled(using: &chance)
            rows = order.map { page.rows[$0] }
            now = order.firstIndex(of: row) ?? row
        }
        let scroll = round % 3 == 0 ? Int.random(in: 0...200, using: &chance) : page.scroll
        return (MadeUpPage(rows: rows, scroll: scroll), now)
    }
}
