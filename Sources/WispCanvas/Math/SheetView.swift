import SwiftUI

/// Any board on its sheet of paper. Use it wherever a `BoardView` would go: it is one for the engine's own boards.
///
/// Give it a new layout whenever the board grows. New parts are drawn on, known ones glide to their new place, and the view
/// costs nothing once it is still. Call `SheetLayout.warmUp()` when the app starts, so that the first board does not wait for
/// its fonts.
public struct SheetView: View {
    private let laidOut: LaidOutSheet
    private let progress: Double?
    private let showsPaper: Bool

    /// - Parameters:
    ///   - progress: A fixed moment for a still picture, from 0 (nothing yet) to 1 (done). Nil plays every arrival live.
    ///   - showsPaper: False leaves the background to the view behind.
    public init(laidOut: LaidOutSheet, progress: Double? = nil, showsPaper: Bool = true) {
        self.laidOut = laidOut
        self.progress = progress
        self.showsPaper = showsPaper
    }

    public var body: some View {
        content
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(laidOut.spokenSummary)
            .accessibilityAddTraits(.isImage)
    }

    private func math(_ source: some InkSource, _ paper: LaidOutBoard) -> some View {
        MathInkView(source: source, paper: paper, progress: progress, showsPaper: showsPaper)
    }

    @ViewBuilder private var content: some View {
        switch laidOut {
        case let .ink(board): BoardView(laidOut: board, progress: progress, showsPaper: showsPaper)
        case let .lines(board): math(board, MathSheet.paper(title: board.board.title, size: board.size, room: board.room))
        case let .diagram(board): math(board, MathSheet.paper(title: board.title, size: board.size, room: board.room))
        case let .plane(board): PlaneView(plane: board, paper: MathSheet.paper(title: board.title, size: board.size, room: board.room), progress: progress, showsPaper: showsPaper)
        }
    }
}

/// The engine's paper and title, with math in the engine's ink on top.
private struct MathInkView<Source: InkSource>: View {
    let source: Source
    let paper: LaidOutBoard
    let progress: Double?
    let showsPaper: Bool

    @Environment(\.colorScheme) private var colorScheme
    /// The ink keeps the largest room it has had, so that nothing is cut off while a sheet shrinks around it.
    @State private var inkSize = CGSize.zero

    private var room: CGSize { CGSize(width: max(inkSize.width, paper.size.width), height: max(inkSize.height, paper.size.height)) }

    var body: some View {
        ZStack(alignment: .topLeading) {
            BoardView(laidOut: paper, progress: progress, showsPaper: showsPaper)
            InkStage(source: source, theme: .resolved(for: colorScheme), size: room, progress: progress)
                .frame(width: room.width, height: room.height)
                .allowsHitTesting(false)
        }
        .frame(width: paper.size.width, height: paper.size.height, alignment: .topLeading)
        .onChange(of: paper.size, initial: true) { _, size in
            inkSize = CGSize(width: max(inkSize.width, size.width), height: max(inkSize.height, size.height))
        }
    }
}
