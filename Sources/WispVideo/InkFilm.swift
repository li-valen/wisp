import Foundation
import WispVisuals

/// Renders any `MovingPicture` to a film, in the background.
public struct InkFilm: VideoMaker {
    public init() {}

    public func progress(of _: VideoOrder) -> AsyncStream<VideoProgress> {
        AsyncStream { continuation in
            continuation.yield(.failed("Films are not made yet."))
            continuation.finish()
        }
    }
}
