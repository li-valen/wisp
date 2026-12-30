import AppKit
import SwiftUI
import XCTest
@testable import Wisp

/// The slip that says that Wisp listens: when it is there, what it says, and that it is in nobody's way. Its windows are made and never shown.
@MainActor
final class ListeningSlipTests: XCTestCase {
    private var pointer = CGPoint(x: 700, y: 400), ended = 0
    private lazy var drawings = Drawings(displays: { TwoDisplays.all }, pointer: { [unowned self] in pointer })
    private let board = ListeningBoard()
    private lazy var window = ListeningWindow(board, in: drawings) { _ in }

    private func up() throws -> (paper: NSPanel, cross: NSPanel) {
        _ = window
        board.onEnd = { [weak self] in self?.ended += 1 }
        board.show(ListeningNews(stage: .listening))
        return (try XCTUnwrap(window.paper), try XCTUnwrap(window.cross))
    }

    func testItNeverTakesTheKeyboardAndOnlyTheCrossTakesClicks() throws {
        let (paper, cross) = try up()
        for panel in [paper, cross] {
            XCTAssertFalse(panel.canBecomeKey)
            XCTAssertTrue(panel.styleMask.contains(.nonactivatingPanel))
            XCTAssertTrue(panel.collectionBehavior.isSuperset(of: [.canJoinAllSpaces, .fullScreenAuxiliary]))
        }
        XCTAssertTrue(paper.ignoresMouseEvents)
        XCTAssertFalse(cross.ignoresMouseEvents)
        XCTAssertTrue(paper.frame.contains(cross.frame))
        drawings.isLending = true
        XCTAssertTrue(cross.ignoresMouseEvents, "Wisp uses the mouse itself")
        drawings.isLending = false
        XCTAssertFalse(cross.ignoresMouseEvents)
    }

    func testItIsThereForExactlyAsLongAsThereIsNews() throws {
        let (paper, _) = try up()
        XCTAssertEqual(drawings.ownWindows[.listening], paper.frame, "boards keep clear of it")
        board.show(ListeningNews(stage: .talking(isHeard: false)))
        XCTAssertTrue(window.paper === paper)
        board.show(nil)
        XCTAssertNil(window.paper)
        XCTAssertNil(drawings.ownWindows[.listening])
    }

    /// Stop comes first, and is where it always is.
    func testTheSlipOfATaskHasItsPlace() throws {
        let work = WorkSlipWindow(drawings) { _ in }
        drawings.workSlips.show(WorkSlip("Typing", buttons: [.init(name: "Stop") {}]), for: .task)
        let usual = try XCTUnwrap(work.panel).frame
        drawings.workSlips.show(nil, for: .task)
        let (paper, cross) = try up()
        XCTAssertTrue(paper.frame.intersects(usual), "Alone it hangs in the middle")
        drawings.workSlips.show(WorkSlip("Typing", buttons: [.init(name: "Stop") {}]), for: .task)
        XCTAssertEqual(try XCTUnwrap(work.panel).frame, usual)
        XCTAssertFalse(paper.frame.intersects(usual))
        XCTAssertTrue(paper.frame.contains(cross.frame))
    }

    func testTheMicrophoneIsOnlyColorfulWhileItIsOn() {
        for stage in [ListeningNews.Stage.listening, .thinking, .working, .talking(isHeard: true)] { XCTAssertTrue(ListeningNews(stage: stage).isMicrophoneOpen) }
        for stage in [ListeningNews.Stage.opening, .talking(isHeard: false)] { XCTAssertFalse(ListeningNews(stage: stage).isMicrophoneOpen) }
        board.show(ListeningNews(stage: .listening))
        board.hears(0.6)
        XCTAssertEqual(board.level, 0.6)
        board.show(ListeningNews(stage: .talking(isHeard: false)))
        XCTAssertEqual(board.level, 0)
        board.hears(0.6)
        XCTAssertEqual(board.level, 0)
    }
}

/// What it looks like. Set WISP_SHOTS to a folder to get the pictures.
@MainActor
final class ListeningSlipShots: XCTestCase {
    private static let states: [(name: String, news: ListeningNews, level: Double)] = [
        ("1-opening", .init(stage: .opening), 0), ("2-listening", .init(stage: .listening), 0.12), ("3-hearing", .init(stage: .listening, words: "where is the chart button"), 0.8),
        ("4-long", .init(stage: .listening, words: "and then move the picture to the middle of the second slide"), 0.5), ("5-thinking", .init(stage: .thinking), 0.1),
        ("6-talking", .init(stage: .talking(isHeard: true)), 0.1), ("7-talking-deaf", .init(stage: .talking(isHeard: false)), 0), ("8-working", .init(stage: .working), 0.1),
    ]

    func testRenderEachState() throws {
        guard let folder = ProcessInfo.processInfo.environment["WISP_SHOTS"] else { throw XCTSkip("Set WISP_SHOTS to a folder") }
        try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
        for state in Self.states { try write(picture(state.news, state.level), to: "\(folder)/\(state.name).png") }
        try write(VStack(spacing: 10) {
            WorkSlipView(slip: WorkSlip("Typing into Calendar", buttons: [.init(name: "Stop") {}]))
            ForEach(Self.states, id: \.name) { self.picture($0.news, $0.level) }
        }, to: "\(folder)/all.png")
    }

    private func picture(_ news: ListeningNews, _ level: Double) -> some View {
        let board = ListeningBoard()
        board.show(news)
        board.hears(level)
        let slip = ZStack(alignment: .trailing) {
            ListeningSlip(board: board)
            ListeningCross {}.padding(.trailing, 4)
        }
        return HStack(spacing: 0) {
            ForEach([Color.white, Color(white: 0.13)], id: \.self) { slip.padding(14).background($0) }
        }
    }

    private func write(_ view: some View, to file: String) throws {
        let renderer = ImageRenderer(content: view)
        renderer.scale = 2
        try XCTUnwrap(NSBitmapImageRep(cgImage: try XCTUnwrap(renderer.cgImage)).representation(using: .png, properties: [:])).write(to: URL(filePath: file))
    }
}
