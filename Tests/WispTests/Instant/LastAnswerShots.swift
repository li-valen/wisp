import AppKit
import SwiftUI
import WispHandsCore
import XCTest
@testable import Wisp

/// The two buttons beside the last answer. No window opens. Set WISP_SHOTS to a folder to get the pictures.
@MainActor
final class LastAnswerShots: InstantTestCase {
    private func picture(_ view: some View) throws -> NSBitmapImageRep {
        let host = NSHostingView(rootView: view.frame(width: PanelView.width - 36).padding(18).font(Theme.bodyFont).foregroundStyle(Theme.ink.ink.color).background { PaperSheet() }.environment(\.colorScheme, .light))
        // A long answer only gets its height once it was laid out.
        for _ in 0 ..< 3 {
            host.frame = CGRect(origin: .zero, size: host.fittingSize)
            host.layoutSubtreeIfNeeded()
            RunLoop.main.run(until: .now + 0.05)
        }
        let image = try XCTUnwrap(host.bitmapImageRepForCachingDisplay(in: host.bounds))
        host.cacheDisplay(in: host.bounds, to: image)
        return image
    }

    func testRenderTheButtons() async throws {
        guard let path = ProcessInfo.processInfo.environment["WISP_SHOTS"] else { throw XCTSkip("Set WISP_SHOTS to a folder") }
        try FileManager.default.createDirectory(atPath: path, withIntermediateDirectories: true)
        let long = Array(repeating: "Open the File menu and choose Export. A window comes up where you pick PDF, and at the bottom of it is the button.", count: 6).joined(separator: " ")
        for (name, question, reply) in [
            ("last-answer", "Where do I save this?", "It is in the File menu."), ("last-answer-long", "How do I export this document as a PDF, and where does it go after that, on this Mac?", long), ("last-answer-none", "", ""),
            ("last-answer-one-word", "Is it?", "Yes."),
        ] {
            let app = try app()
            (app.lastQuestion, app.lastReply, app.hasMemory) = (question, reply, true)
            let image = try picture(ConversationSection(state: app))
            try XCTUnwrap(image.representation(using: .png, properties: [:])).write(to: URL(filePath: path).appending(path: "\(name).png"))
            await app.shutdown()
        }
        let app = try app()
        let faces = HStack(spacing: 24) {
            LastAnswerButtons(state: app)
            LastAnswerButtons(state: app, isCopied: true)
            ForEach([InkGlyph.copy, .insert], id: \.self) { InkGlyphView(glyph: $0, side: 60) }
        }
        try XCTUnwrap(try picture(faces).representation(using: .png, properties: [:])).write(to: URL(filePath: path).appending(path: "last-answer-faces.png"))
        await app.shutdown()
    }

    /// The panel gets no wider or higher by them, and what it says is all there.
    func testTheRowHasRoomForThem() async throws {
        let app = try app()
        (app.lastReply, app.hasMemory) = ("It is in the File menu.", true)
        func height(_ view: some View) -> CGFloat { NSHostingView(rootView: view.frame(width: PanelView.width - 36).font(Theme.bodyFont)).fittingSize.height }
        for question in ["", "Where do I save this?"] {
            app.lastQuestion = question
            let head = question.isEmpty ? height(Text("Last answer").panelCaption()) : height(AskedQuestion(words: question))
            let without = head + height(AnswerText(answer: app.lastReply)) + height(ForgetButton(shelf: app.shelf, diary: app.diary, onForget: {})) + 2 * 6
            XCTAssertLessThanOrEqual(height(ConversationSection(state: app)), without + 2, "no higher than without them: \(question)")
        }
        await app.shutdown()
    }
}
