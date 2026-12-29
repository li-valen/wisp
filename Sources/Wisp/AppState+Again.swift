import CoreGraphics
import WispCore

/// "Say that again": the last answer once more with everything that it showed, and not only its words. Claude is not asked. The pictures that are taken for it never
/// leave this Mac: they only say where the things are now.
extension AppState {
    /// Nil if there is nothing to show with these words.
    func shownAgain(with words: String) -> ToldAnswer? {
        guard let told = drawings.told.upTo(words), told.shown.contains(where: { isDrawing || isHidden || $0.isPlace }) else { return nil }
        return told
    }

    /// Says these words and shows everything as it was shown with them. Whatever stands in the way of that, the words are said.
    func tellAgain(_ words: String, showing told: ToldAnswer?) async throws {
        typed.answered()
        speaker.expectAnswer(to: lastQuestion)
        drawings.bringsLostBoard()
        let hasSetOut = told.map(setsOut) ?? false
        guard let told, let pictures = try await looksAgain() else {
            sayAll(words)
            try await waitForSpeechToEnd()
            return phase = .idle
        }
        aimDrawings(at: pictures)
        drawings.beginsAgain(on: pictures, isDrawing: isDrawing)
        let searches = drawings.bringsAgain(told, hasSetOut: hasSetOut)
        sayAll(words)
        let places = await places(of: searches, on: pictures)
        try Task.checkCancellation()
        try await waitWhilePaused()
        drawings.found(searches, at: places)
        try await waitForSpeechToEnd()
        drawings.endsAgain()
        try await tellTheRest()
        phase = .idle
        drawings.voiceEnded()
        try await pause(for: Timing.pointLinger)
        leaveThePoint()
    }

    private func sayAll(_ words: String) {
        let (rest, sentences) = SpeechChunker().appending(words)
        (sentences + rest.finish()).forEach(say)
    }

    /// The companion sets out for the first thing at once. By the time that it is there, it is known whether that has moved.
    private func setsOut(for told: ToldAnswer) -> Bool {
        guard !isHidden, let first = told.shown.first(where: { isDrawing || $0.isPlace }), let job = first.job, camera.displayFrames().contains(first.display) else { return false }
        overlay?.setOut(for: job)
        return true
    }

    private func looksAgain() async throws -> [CapturedScreen]? {
        do {
            return try await camera.capture(isPointing: false)
        } catch {
            try Task.checkCancellation()
            overlay?.returnHome()
            return nil  // without the permission, or with no display: the words are still true
        }
    }

    private func places(of searches: [Drawings.Search], on pictures: [CapturedScreen]) async -> [ToldAnswer.Whereabouts] {
        let finder = MarkFinder(
            controls: { [hands] in try await hands.controlsInFront() }, picture: { frame in pictures.first { $0.displayFrame == frame }?.image }, reader: drawings.reader
        )
        let windows = pictures.lazy.compactMap(\.desk).first
        var places = searches.map { $0.mark.anchors.isEmpty && $0.mark.isWhereItWas(among: windows) ? ToldAnswer.Whereabouts.unmoved : .gone }
        for display in pictures.map(\.displayFrame) {
            let wanted = searches.indices.filter { searches[$0].place != nil && searches[$0].mark.display == display }
            let things = wanted.flatMap { index in searches[index].mark.anchors.map { (index: index, anchor: $0) } }
            guard !things.isEmpty else { continue }
            let found = await finder.places(of: things.map(\.anchor.thing), on: display)
            for (thing, place) in zip(things, found) {
                guard places[thing.index] == .gone, let place else { continue }
                let now = ToldAnswer.Whereabouts.found(thing.anchor, at: place)
                if searches[thing.index].mark.isInSight(at: now, among: windows) { places[thing.index] = now }
            }
        }
        return places
    }
}
