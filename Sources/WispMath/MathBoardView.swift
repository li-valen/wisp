import SwiftUI

/// Draws a math board and brings each change in with motion.
///
///     MathBoardView(laidOut: board)                       // hand it a new layout whenever the board changes
///     MathBoardStage(board: board, isSettled: isDone)     // or let it do the layout, off the main thread
///
/// New lines wipe in from the left behind a coral band, one after another, within 280 ms. With Reduce Motion they only fade.
/// It draws nothing between changes. Pass `isStill` for a picture.
public struct MathBoardView: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private let laidOut: LaidOutMathBoard
    private let theme: MathTheme?
    private let isStill: Bool

    public init(laidOut: LaidOutMathBoard, theme: MathTheme? = nil, isStill: Bool = false) {
        self.laidOut = laidOut
        self.theme = theme
        self.isStill = isStill
    }

    public var body: some View {
        let theme = theme ?? .matching(colorScheme)
        Group {
            if isStill {
                MathCanvas(scene: .still(laidOut), theme: theme)
            } else {
                MovingMathBoard(laidOut: laidOut, theme: theme, isReduced: reduceMotion)
            }
        }
        .frame(width: laidOut.size.width, height: laidOut.size.height)
        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        .accessibilityElement()
        .accessibilityLabel(laidOut.board.spokenSummary)
    }
}

public extension MathTheme {
    static func matching(_ scheme: ColorScheme) -> MathTheme { scheme == .dark ? dark : light }
}

/// Fills its space with a math board. Fonts, typesetting and layout stay off the main thread, also the first time.
public struct MathBoardStage: View {
    @Environment(\.colorScheme) private var colorScheme

    private let board: MathBoard
    private let isSettled: Bool
    private let theme: MathTheme?
    @State private var laidOut: LaidOutMathBoard?

    public init(board: MathBoard, isSettled: Bool = false, theme: MathTheme? = nil) {
        self.board = board
        self.isSettled = isSettled
        self.theme = theme
    }

    private struct Request: Equatable {
        let board: MathBoard
        let size: CGSize
        let isSettled: Bool
        let theme: MathTheme
    }

    public var body: some View {
        GeometryReader { space in
            let theme = theme ?? .matching(colorScheme)
            let request = Request(board: board, size: space.size, isSettled: isSettled, theme: theme)
            Group {
                if let laidOut {
                    MathBoardView(laidOut: laidOut, theme: theme)
                } else {
                    RoundedRectangle(cornerRadius: 22, style: .continuous).fill(Color(cgColor: theme.paper.cgColor))
                }
            }
            .task(id: request) {
                let next = await MathBoardLayout.layoutInBackground(request.board, in: request.size, isSettled: request.isSettled, theme: request.theme)
                if !Task.isCancelled { laidOut = next }
            }
        }
    }
}

/// Runs a clock only while something moves.
private struct MovingMathBoard: View {
    let laidOut: LaidOutMathBoard
    let theme: MathTheme
    let isReduced: Bool

    @State private var motion: MathBoardMotion?
    @State private var isMoving = true

    var body: some View {
        TimelineView(.animation(minimumInterval: nil, paused: !isMoving)) { timeline in
            if let motion {
                let now = isMoving ? timeline.date.timeIntervalSinceReferenceDate : .infinity
                MathCanvas(scene: motion.scene(at: now, isReduced: isReduced), theme: theme)
            } else {
                Color(cgColor: theme.paper.cgColor)
            }
        }
        .onChange(of: laidOut, initial: true) { _, next in advance(to: next) }
        .task(id: laidOut) {
            if laidOut.isProvisional {
                let whole = await MathBoardLayout.layoutInBackground(laidOut.board, in: laidOut.size, isSettled: laidOut.isSettled, theme: theme)
                guard !Task.isCancelled else { return }
                advance(to: whole)
            }
            guard let end = motion?.end else { return }
            try? await Task.sleep(for: .seconds(max(0, end - Date.timeIntervalSinceReferenceDate) + 0.03))
            if !Task.isCancelled { isMoving = false }
        }
    }

    private func advance(to next: LaidOutMathBoard) {
        let now = Date.timeIntervalSinceReferenceDate
        motion = motion?.advanced(to: next, at: now) ?? MathBoardMotion(next, at: now)
        isMoving = true
    }
}

private struct MathCanvas: View {
    let scene: MathBoardScene
    let theme: MathTheme

    var body: some View {
        Canvas(opaque: true) { context, _ in
            context.withCGContext { MathBoardPainter(theme: theme, scene: scene, cg: $0).paint() }
        }
    }
}
