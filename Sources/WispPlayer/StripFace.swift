import WispCanvas
import WispVisuals

/// What the strip under the picture shows at its right end.
public enum StripFace: Equatable, Sendable {
    /// Nothing moves here, or not yet.
    case bare
    /// A quiet button with words, because nobody could guess that there is something to see.
    case offer(Offer)
    /// The steps are being fetched.
    case asking
    /// They did not come.
    case failed
    case controls(Controls)

    public enum Offer: Equatable, Sendable {
        case animation
        /// The same with Reduce Motion, where the steps are still pictures.
        case steps
        case again

        public var words: String {
            switch self {
            case .animation: return "Open animation"
            case .steps: return "Show the steps"
            case .again: return "Play again"
            }
        }
    }

    public struct Controls: Equatable, Sendable {
        var isRunning: Bool
        /// How much is done, from 0 to 1.
        var part: Double
        /// Where on the way something new begins.
        var ticks: [Double] = []
        var speed = Speed.usual
    }

    /// While it plays, for a picture without a window.
    public static func playing(_ reel: Reel, part: Double) -> StripFace {
        .controls(Controls(isRunning: true, part: part, ticks: Show(reel).ticks))
    }

    /// Its ink on a sheet, for a picture without a window.
    public func marks(on page: InkPage, theme: CanvasTheme = .light) -> [InkMark] { StageStrip(on: page, face: self).marks(theme) }

    /// The words that stand there instead of a button.
    var note: String? {
        switch self {
        case .asking: return "One moment"
        case .failed: return "That did not work"
        case .bare, .offer, .controls: return nil
        }
    }
}

/// What can be pressed in the strip.
public enum StripButton: Hashable, Sendable {
    /// Opens it, plays it again, pauses it, or goes on.
    case play
    /// The line that can be dragged along.
    case track
    case speed
}
