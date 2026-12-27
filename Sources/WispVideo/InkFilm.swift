import Foundation
import WispVisuals

/// Renders a reel to a film with the painters of the board, in the background.
public struct InkFilm: VideoMaker {
    public init() {}

    public func progress(of _: VideoOrder) -> AsyncStream<VideoProgress> {
        AsyncStream { continuation in
            continuation.yield(.failed("Films are not made yet."))
            continuation.finish()
        }
    }
}
