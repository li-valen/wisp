import CoreGraphics
import Foundation

/// A film of a stage. Only ever made because the user pressed "Make a video" or asked for one.
public struct VideoOrder: Sendable, Identifiable {
    public enum Style: String, Sendable {
        /// The same ink as on the board, rendered by Wisp itself.
        case ink
        /// Through a Manim that the user has installed. Wisp writes the script from the stage. Code from an answer is never run.
        case manim
    }

    public let id: UUID
    public let reel: Reel
    public let style: Style
    public let isDark: Bool
    /// Pixels for one point.
    public let scale: CGFloat
    public let framesPerSecond: Int
    /// Seconds that the first and the last picture stand still.
    public let rest: Double

    public init(_ reel: Reel, style: Style = .ink, isDark: Bool, scale: CGFloat = 3, framesPerSecond: Int = 60, rest: Double = 1, id: UUID = UUID()) {
        (self.reel, self.style, self.isDark, self.scale) = (reel, style, isDark, scale)
        (self.framesPerSecond, self.rest, self.id) = (framesPerSecond, rest, id)
    }
}

/// How far a film is. The board shows it, and the user can go on with anything meanwhile.
public enum VideoProgress: Equatable, Sendable {
    case waiting
    /// From 0 to 1.
    case making(Double)
    case done(URL)
    case failed(String)
    case cancelled
}

/// Makes films in the background, one at a time, at a low priority. Ends early and cleans up when its task is cancelled.
public protocol VideoMaker: Sendable {
    func progress(of order: VideoOrder) -> AsyncStream<VideoProgress>
}
