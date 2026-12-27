import WispHandsCore

// What HeadStart has added to the hands' protocols. A part that wraps another one has to pass it on: left out, a look that
// Claude has not seen would change what its numbers mean, and `e7` could click Tuesday for Monday.

extension TrackedListing {
    public func preview(isNew: Bool) async throws -> ElementList {
        try await looking(isNew: isNew) { try await listing.preview(isNew: isNew) }
    }

    public func adopt(_ list: ElementList) async {
        await told.note(list)
        await listing.adopt(list)
    }
}

extension LiveSettler {
    /// The later of what the app has reported and what the pictures show. So an early look does not count once anything has
    /// changed that the app kept to itself. For an app that cannot be heard the pictures speak alone. Nil if there is nothing to
    /// go by, and then no early look counts either.
    public func lastChange() async -> ContinuousClock.Instant? {
        let (heard, seen) = (await lastReport(), await changes.lastChange(since: step))
        return [heard, seen].compactMap { $0 }.max()
    }

    /// Nil if the app has reported nothing, or cannot be heard. The hands say "now" for that. Asked again they say a later now,
    /// while the time of a report that has just come in stays the same.
    private func lastReport() async -> ContinuousClock.Instant? {
        for _ in 0..<2 {
            let asked = clock.now
            guard let report = await events.lastChange() else { return nil }
            if report < asked { return report }
        }
        return nil
    }
}
