import Combine
import Foundation
import WispVisuals

/// Plays one stage at a time. It owns the clock, and there is only one while something runs.
@MainActor
public final class StagePlayer: ObservableObject {
    @Published public private(set) var playback: Playback

    public init(_ reel: Reel) { playback = Playback(reel) }
}
