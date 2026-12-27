/// Says where a thing is, picture by picture, so that a label or a drawing can stay on it while the user scrolls.
public struct TargetFollower: Sendable {
    private let frames: any LiveFrames

    public init(frames: any LiveFrames) {
        self.frames = frames
    }

    /// `thing` is in pixels of `frame`. Its place always counts from there. Sends the first place and then every new one;
    /// a slow reader misses some but gets the newest. `.lost` means hide it, and it may come back. Ends with the feed, and
    /// stops working once nobody listens.
    public func follow(_ thing: PixelRect, from frame: LiveFrame) -> AsyncStream<TrackedPlace> {
        let arrivals = frames.arrivals(of: frame.display.id)
        // The frame itself holds on to a buffer of the capture stream.
        let (display, gray) = (frame.display, frame.gray)
        let (places, continuation) = AsyncStream.makeStream(of: TrackedPlace.self, bufferingPolicy: .bufferingNewest(1))
        let work = Task {
            // Always the first look. Going from one picture to the next, small errors would add up.
            let search = PatchSearch(for: thing, of: gray)
            var twin: Double?
            var last: TrackedPlace?
            for await new in arrivals {
                let place = new.display != display ? nil : search?.place(in: new.gray) {
                    let known = twin ?? search?.strongestTwin() ?? 1
                    twin = known
                    return known
                }
                if (place ?? .lost) != last { continuation.yield(place ?? .lost) }
                last = place ?? .lost
            }
            continuation.finish()
        }
        continuation.onTermination = { _ in work.cancel() }
        return places
    }
}
