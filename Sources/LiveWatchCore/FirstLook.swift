import CoreGraphics
import WispHandsCore

/// What a question begins with: the pictures of every screen for Claude, and how the screens looked. It holds on to no frame,
/// so a head start may keep a few of these.
public struct FirstLook: Sendable {
    /// The screen with the pointer first and as number 1.
    public let pictures: [HandsPicture]
    let shown: [SentPicture]

    /// `pointer` is in Quartz points. Takes a few milliseconds, so not on the main thread.
    public init(_ frames: [LiveFrame], pointer: CGPoint) throws {
        guard !frames.isEmpty else { throw LiveFeedError.noSuchDisplay }
        (pictures, shown) = try SendGate.first(of: frames, pointer: pointer)
    }

    /// Whether every screen still looks the same. The pointer does not count, but which screen it is on does: that is number 1.
    public func looksLike(_ other: FirstLook) -> Bool {
        shown.map(\.screen) == other.shown.map(\.screen) && zip(shown, other.shown).allSatisfy {
            $0.display == $1.display && PictureDiff().areas(from: $0.gray, to: $1.gray).isEmpty
        }
    }
}
