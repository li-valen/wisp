import AppKit
import HeadStartCore
import SwiftUI
import WispHandsCore
import XCTest
@testable import Wisp

/// Renders what a short command can show: the slip beside the ember, the question before a risky click, and the panel. No window opens. Set WISP_SHOTS to
/// a folder to get the pictures.
@MainActor
final class InstantShots: InstantTestCase {
    /// Whatever is said or shown after a command. The other tests have them from the app itself.
    private static let words = [
        "That's the end.", "That's the top.", "That didn't scroll.", "Okay, I left it.", "Stopped.", AppState.wordsWithoutPointer,
        "That's as far as it goes.", "Another window came up.", "Nothing there takes keys.",
        "Passwords are yours to type.", "I didn't send it, because you didn't answer.",
        "Volume 40%", "Muted", InstantHands.withoutVolume, "Notes is open behind this.", "scholar.google.com is open behind this.", "Visual Studio Code is open, but has no window yet.", "You're typing in that window, so I didn't open it.", "I can't find that app.",
        InstantHands.withoutCursor, InstantHands.copiedAsWell, InstantHands.onlyCopied, InstantHands.notPasted, "Stopped. \(InstantHands.onClipboard)", "The cursor went elsewhere, so only a part of it is there.", AppState.withoutAnswer,
    ]

    private func folder() throws -> URL {
        guard let path = ProcessInfo.processInfo.environment["WISP_SHOTS"] else { throw XCTSkip("Set WISP_SHOTS to a folder") }
        try FileManager.default.createDirectory(atPath: path, withIntermediateDirectories: true)
        return URL(filePath: path)
    }

    func testRenderTheSlips() throws {
        let folder = try folder()
        let screen = CGRect(x: 0, y: 0, width: 1512, height: 982)
        func ember(_ words: String, at x: Double) -> some View {
            let model = CompanionModel()
            model.isMotionReduced = true
            model.bubble = CompanionModel.Bubble(text: words, placement: BubblePlacement(beside: CGPoint(x: x, y: 500), in: screen))
            return CompanionView(model: model).frame(width: 560, height: 74).clipped()
        }
        let sheet = VStack(spacing: 10) {
            ForEach(Self.words, id: \.self) { words in
                HStack(spacing: 0) {
                    ember(words, at: 300).background(.white)
                    ember(words, at: 1450).background(Color(white: 0.16))
                }
            }
        }
        try save(sheet.padding(16).background(Color(white: 0.85)), folder.appending(path: "instant-slips.png"))
    }

    func testRenderThePanel() async throws {
        let folder = try folder()
        for (name, isMore, notice) in [("instant-panel", false, "Passwords are yours to type."), ("instant-panel-more", true, "")] {
            let app = try app()
            app.isPanelOpen = true
            app.isShowingMore = isMore
            app.notice = notice.isEmpty ? nil : notice
            let view = NSHostingView(rootView: PanelView(state: app, mostHeight: 1400, onClose: {}, onSizeChange: { _ in }))
            view.frame = CGRect(origin: .zero, size: view.fittingSize)
            view.layoutSubtreeIfNeeded()
            let image = try XCTUnwrap(view.bitmapImageRepForCachingDisplay(in: view.bounds))
            view.cacheDisplay(in: view.bounds, to: image)
            try XCTUnwrap(image.representation(using: .png, properties: [:])).write(to: folder.appending(path: "\(name).png"))
            app.isPanelOpen = false
            await app.shutdown()
        }
    }

    private func save(_ view: some View, _ file: URL) throws {
        let renderer = ImageRenderer(content: view)
        renderer.scale = 2
        let image = try XCTUnwrap(renderer.cgImage)
        try XCTUnwrap(NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])).write(to: file)
    }
}

/// What the panel promises has to work.
final class InstantPanelTests: XCTestCase {
    @MainActor
    func testTheCommandsInThePanelAreUnderstood() {
        let named = MoreSection.commands.matches(of: #/“([^”]+)”/#).map { String($0.1) }
        XCTAssertEqual(named.count, 9)
        let names = OpenNames(apps: { [AppName(name: "Notes", isRunning: true)] }, folders: { [] })
        for sentence in named { XCTAssertNotNil(InstantWords.wish(in: sentence, isSpoken: true, among: names), sentence) }
    }
}
