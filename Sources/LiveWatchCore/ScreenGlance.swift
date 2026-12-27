import WispHandsCore

/// How a display looked while a list was read. Unlike a frame it may be kept.
struct ScreenGlance: Sendable {
    /// A change this close to a control may have moved it as well, in pixels of the picture.
    private static let margin = 64
    /// How far a pixel of a JPEG may be off at the edge of a letter, once both pictures are blurred a little.
    private static let jpegNoise: UInt8 = 24

    let display: LiveDisplay
    let gray: GrayImage
    /// What changed while the list was read. Nobody can say which of the two looks the list is about there.
    private let unsure: [PixelRect]

    /// Nil when the display is not what it was.
    init?(from before: ScreenGlance, to after: ScreenGlance) {
        guard before.display == after.display else { return nil }
        (display, gray) = (after.display, after.gray)
        unsure = PictureDiff().areas(from: before.gray, to: after.gray)
    }

    /// For a list that was read together with a picture of the camera, before the live view began. What looks now as it did then has
    /// looked like that all the time, so it shows what was read. Nil when the display is not what it was.
    init?(given picture: SentPicture, now frame: LiveFrame) {
        guard picture.display == frame.display.id, picture.gray.bounds == frame.gray.bounds,
              let then = SoftPatch(picture.gray, part: picture.gray.bounds)?.image,
              let now = SoftPatch(frame.gray, part: frame.gray.bounds)?.image else { return nil }
        (display, gray) = (frame.display, frame.gray)
        unsure = PictureDiff(noise: Self.jpegNoise).areas(from: then, to: now)
    }

    init(_ frame: LiveFrame) {
        (display, gray, unsure) = (frame.display, frame.gray, [])
    }

    /// Whether the picture shows what was read there.
    func isSure(of area: PixelRect) -> Bool {
        let near = area.padded(by: Self.margin)
        return !unsure.contains { $0.intersection(near) != nil }
    }
}

/// The pictures that show the present. A stream that breaks down leaves its last one behind, and by that nothing ever moves.
struct PresentFrames: Sendable {
    private let frames: any LiveFrames
    private let clock: any WatchClock

    init(_ frames: any LiveFrames, clock: any WatchClock) {
        (self.frames, self.clock) = (frames, clock)
    }

    /// Nil when there is none to be had. Then nobody may go by the pictures, whatever the reason. The next look for Claude meets
    /// the same trouble and reports it. Throws `CancellationError`.
    func frame(of display: LiveDisplay) async throws -> LiveFrame? {
        do {
            let frame = try await frames.frame(of: display.id, seenAfter: clock.now - WatchTiming.present)
            return frame.display == display ? frame : nil
        } catch is LiveFeedError {
            return nil
        }
    }

    /// Of every display, how it looks now, as far as that is known without waiting.
    func glances(since moment: ContinuousClock.Instant) -> [ScreenGlance] {
        frames.displays.compactMap { frames.newest(of: $0.id) }.filter { $0.seenAt >= moment - WatchTiming.present }
            .map(ScreenGlance.init)
    }

    var now: ContinuousClock.Instant { clock.now }
}
