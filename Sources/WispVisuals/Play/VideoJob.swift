import CoreGraphics
import Foundation
import WispCanvas

/// A film of a board that moves. Only ever made because the user pressed "Make a video" or asked for one.
public struct VideoOrder: Sendable, Identifiable {
    public let id: UUID
    /// For the name of the file, as it is read.
    public let title: String
    public let picture: any MovingPicture
    /// The steps, which wait for the voice in a film that has one. Nil for Wisp's plane.
    public let reel: Reel?
    /// Pixels for one point.
    public let scale: CGFloat
    public let framesPerSecond: Int
    /// Seconds that the first and the last picture stand still.
    public let rest: Double

    public init(
        _ picture: any MovingPicture, title: String, scale: CGFloat = 3, framesPerSecond: Int = 60, rest: Double = 1, id: UUID = UUID()
    ) {
        (self.picture, self.title, reel) = (picture, title, (picture as? StageScene)?.reel)
        (self.scale, self.framesPerSecond, self.rest, self.id) = (scale, framesPerSecond, rest, id)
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
