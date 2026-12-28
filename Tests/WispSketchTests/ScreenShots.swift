import CoreGraphics
import SwiftUI
import XCTest
@testable import WispSketch
@testable import WispVisuals
@testable import WispCanvas

/// Notes over a made up screen, to look at:  WISP_SHOTS=<folder> swift test --filter ScreenShots
final class ScreenShots: XCTestCase {
    override func setUpWithError() throws { try XCTSkipIf(shotsFolder == nil) }

    func testSpotlight() throws { try shoot([ScreenNote(.spotlight, MadeUpScreen.formula, label: "This is the rule")], "spotlight") }
    func testSpotlightOnAButton() throws { try shoot([ScreenNote(.spotlight, MadeUpScreen.button, label: "Then publish it")], "spotlight-button") }

    func testBrackets() throws {
        try shoot([ScreenNote(.bracket, MadeUpScreen.loop, label: "Runs twelve times"), ScreenNote(.bracket, MadeUpScreen.formula, label: "The rule")], "bracket")
    }

    func testZoom() throws {
        try shoot([ScreenNote(.zoom, MadeUpScreen.formula, label: "r is the yearly rate"), ScreenNote(.zoom, MadeUpScreen.icon, label: "Bold")], "zoom")
    }

    func testBefore() throws { try shoot([ScreenNote(.before, MadeUpScreen.table)], "before") }
    func testBeforeWithoutRoom() throws { try shoot([ScreenNote(.before, CGRect(x: 60, y: 118, width: 1160, height: 632))], "before-split") }
    func testAfter() throws { try shoot([ScreenNote(.after, MadeUpScreen.sentence, label: "They're going to add it every month now.")], "after") }

    @MainActor
    func testTheViewLooksLikeTheDrawing() throws {
        let sheet = ScreenSheet([ScreenNote(.spotlight, MadeUpScreen.table, label: "In a view")], on: ScreenGround(size: MadeUpScreen.size))
        let screen = try MadeUpScreen(isDark: false).image()
        let renderer = ImageRenderer(content: ScreenNotesView(sheet, isStill: true).background(Image(decorative: screen, scale: 2)))
        renderer.scale = 2
        try save(try XCTUnwrap(renderer.cgImage), "screen-view")
    }

    private func shoot(_ notes: [ScreenNote], _ name: String) throws {
        for isDark in [false, true] {
            let screen = MadeUpScreen(isDark: isDark), earlier = MadeUpScreen(isDark: isDark, total: "39.95")
            let (now, then) = (try screen.image(scale: 4), try earlier.image(scale: 4))
            let texture = try XCTUnwrap(ScreenTexture(now, size: MadeUpScreen.size))
            let place = ScreenGround(size: MadeUpScreen.size, busy: { texture.reading(in: $0) })
            let sheet = ScreenSheet(notes, on: place) { note, area in
                (note.kind == .before ? then : now).cropping(to: CGRect(x: area.minX * 4, y: area.minY * 4, width: area.width * 4, height: area.height * 4))
            }
            XCTAssertEqual(sheet.unseen, [])
            let ground = try screen.image()
            let image = try picture(MadeUpScreen.size) { context in
                context.saveGState()
                context.translateBy(x: 0, y: MadeUpScreen.size.height)
                context.scaleBy(x: 1, y: -1)
                context.draw(ground, in: CGRect(origin: .zero, size: MadeUpScreen.size))
                context.restoreGState()
                sheet.draw(in: context)
            }
            try save(image, "screen-\(name)-\(isDark ? "dark" : "light")")
        }
    }
}
