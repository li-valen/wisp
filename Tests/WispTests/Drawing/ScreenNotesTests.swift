import AppKit
import LiveWatchCore
import WispCanvas
import WispCore
import WispSketch
import WispVisuals
import XCTest
@testable import Wisp

/// A spotlight, a bracket and an enlarged part over a screen: they come with their line and go with the marks. No window is opened here.
@MainActor
final class ScreenNotesTests: XCTestCase {
    private let drawings = Drawings(displays: { TwoDisplays.all }, pointer: { CGPoint(x: 700, y: 500) })

    private func pictures(_ takePart: Shot.Part? = nil) throws -> [CapturedScreen] {
        let picture = SyntheticScreen.blank(TwoDisplays.laptopPicture)
        let image = ScreenImage(jpeg: try ScreenCapture.jpeg(from: picture), label: "", size: TwoDisplays.laptopPicture)
        return [CapturedScreen(image: image, displayFrame: TwoDisplays.laptop.frame, hasCursor: true, takePart: takePart)] + TwoDisplays.pictures().suffix(1)
    }

    private func answer(_ text: String, on pictures: [CapturedScreen]) -> String {
        _ = drawings.begin(question: "Where?", on: pictures, isDrawing: true)
        return drawings.words(in: text) + drawings.finish()
    }

    /// Until every note is on its sheet.
    private func laidOut(_ screen: Int = 0) async throws -> [CGRect] {
        for _ in 0 ..< 400 {
            if let sheet = drawings.screens[screen].notes.values.first?.sheet { return sheet.zones }
            try await Task.sleep(for: .milliseconds(10))
        }
        XCTFail("no sheet")
        return []
    }

    func testANoteIsShownWhereItWasMeasuredAndNeverSpoken() async throws {
        let words = answer("Look here. @spotlight 800 520 160 52 \"This one\"\nThat is it.", on: try pictures())
        XCTAssertFalse(words.contains("@") || words.contains("This one"), words)
        XCTAssertTrue(drawings.hasDrawn)
        XCTAssertEqual(drawings.screens.map(\.hasMarks), [true, false])
        let zones = try await laidOut(), scale = 1512.0 / 1600
        XCTAssertTrue(try XCTUnwrap(zones.first).contains(CGRect(x: 800 * scale, y: 520 * scale, width: 160 * scale, height: 52 * scale)))
        let middle = CGPoint(x: 880 * scale, y: 982 - 546 * scale)
        XCTAssertTrue(drawings.screens[0].markedAreas.contains { $0.contains(middle) }, "boards keep off it")
    }

    func testTheyGoWithTheMarks() async throws {
        _ = answer("@bracket 800 520 160 152 \"These\"\n@circle 100 100 40 40\nHere.", on: try pictures())
        XCTAssertTrue(drawings.screens.hasMarks)
        drawings.removeMarks()
        XCTAssertFalse(drawings.screens.hasMarks)
        XCTAssertEqual(drawings.screens[0].notes, [:])
        try await Task.sleep(for: .milliseconds(80))
        XCTAssertEqual(drawings.screens[0].notes, [:], "a sheet that comes late is not shown")
    }

    /// A zoom takes a sharp picture of its part, and makes do with the one that Claude got when that fails.
    func testAZoomIsSharpWhereItCanBe() async throws {
        struct Refused: Error {}
        let taken = Taken()
        let sharp: Shot.Part = { area in
            await taken.add(area)
            return await SyntheticScreen.blank(PixelSize(width: Int(area.width) * 2, height: Int(area.height) * 2))
        }
        let parts: [Shot.Part?] = [sharp, { _ in throw Refused() }, nil]
        for part in parts {
            _ = answer("@zoom 800 520 60 32 \"Small print\"\nHere.", on: try pictures(part))
            let zones = try await laidOut()
            XCTAssertEqual(zones.count, 3, "the place, its picture and its name")
            let screen = drawings.screens[0], covered = screen.markedAreas
            for zone in zones { XCTAssertTrue(covered.contains { $0.contains(CGPoint(x: zone.midX, y: 982 - zone.midY)) }, "boards keep off all of it") }
            XCTAssertEqual(MarksLayer(screen: screen).marks.room, [], "the frame that stands for it is never drawn")
            XCTAssertEqual(screen.room, zones, "and new marks keep off it once it is kept")
            drawings.removeMarks()
        }
        let areas = await taken.areas
        XCTAssertEqual(areas.count, 1)
    }

    /// Where a brace would lie on words, the area is shown like every other one, with the label of that.
    func testABracketWithoutRoomIsATint() {
        let note = ScreenNote(.bracket, CGRect(x: 400, y: 200, width: 200, height: 100), label: "same day")
        let screen = DrawnScreen(id: 1, displayFrame: CGRect(x: 0, y: 0, width: 1600, height: 1000), picture: PixelSize(width: 1600, height: 1000))
            .adding(note.frame, note: DrawnNote(note: note, sent: .now))
        let crowded = ScreenGround(size: screen.displayFrame.size, busy: { $0.width * $0.height })
        let drawn = screen.noting(0, on: ScreenSheet([note], on: crowded))
        XCTAssertEqual(drawn.shown, [note.frame])
        XCTAssertEqual(drawn.notes.count, 0)
        XCTAssertEqual(screen.noting(0, on: ScreenSheet([note], on: ScreenGround(size: screen.displayFrame.size))).notes.count, 1)
    }

    func testAPartOfAScreenIsPutWhereItBelongs() {
        drawings.parts = { [3: PartOrigin(screen: 1, x: 200, y: 100)] }
        _ = drawings.begin(question: "Where?", on: TwoDisplays.pictures(), isDrawing: true)
        _ = drawings.words(in: "@spotlight 10 20 30 40 s3\n@zoom 10 20 30 40 s7\n@spotlight 10 20\n")
        XCTAssertEqual(drawings.screens[0].notes.values.map(\.note), [ScreenNote(.spotlight, CGRect(x: 210, y: 120, width: 30, height: 40))])
    }

    func testClaudeIsToldOfThem() {
        XCTAssertTrue(VoicePrompt.system(isDrawing: true).contains("never text\nAs @box: @spotlight, @bracket, @zoom\n"))
        XCTAssertTrue(AnswerSplitter.commands.isSuperset(of: ScreenNote.names))
    }

    /// For Claude it is what it sent, and not the frame that stands for it in the list of marks.
    func testTheNextQuestionSaysWhatWasThere() async throws {
        let shots = try pictures()
        _ = answer("@spotlight 800 520 160 52 \"This one\"\n@circle 100 100 40 40 \"That\"\nHere.", on: shots)
        _ = try await laidOut()
        let note = try XCTUnwrap(drawings.keeper.note(on: shots))
        XCTAssertTrue(note.contains("@spotlight 800 520 160 52 \"This one\""), note)
        XCTAssertFalse(note.contains("@box"), note)
    }

    /// A dimmed screen that stays for hours is nothing that anybody means by "keep that". A bracket is.
    func testABracketCanBeKeptAndASpotlightGoes() async throws {
        _ = answer("@spotlight 800 520 160 52 \"This one\"\nHere.", on: try pictures())
        _ = try await laidOut()
        XCTAssertFalse(drawings.keepMarks(), "so Claude hears of it")
        _ = answer("@spotlight 800 520 160 52 \"This one\"\n@bracket 400 520 160 152 \"These\"\nHere.", on: try pictures())
        _ = try await laidOut()
        XCTAssertTrue(drawings.keepMarks())
        XCTAssertEqual(drawings.keeper.kept.flatMap { kept in kept.screen.left.map { kept.screen.notes[$0]?.note.kind } }, [.bracket])
    }

    private actor Taken {
        var areas: [CGRect] = []
        func add(_ area: CGRect) { areas.append(area) }
    }
}
