import Foundation
import os
import WispVisuals

/// Renders any `MovingPicture` to a film, in the background: the same ink as on the board, silent or with the spoken answer.
///
///     InkFilm(into: folder)                                             // silent
///     InkFilm(into: folder, saying: MacNarrator.reading(sentences))     // with a voice
///
/// One film is made at a time, whoever asks. It goes into the folder when it is whole, so there is never half a one.
public struct InkFilm: VideoMaker {
    private static let queue = FilmQueue()

    private let folder: SaveFolder
    private let narration: Narration.Source?

    /// The first words of the answer are also the first ones of the film, because the steps of a stage count from there.
    public init(into folder: SaveFolder, saying narration: Narration.Source? = nil) { (self.folder, self.narration) = (folder, narration) }

    public func progress(of order: VideoOrder) -> AsyncStream<VideoProgress> {
        AsyncStream { stream in
            let task = Self.queue.add { stream.yield(.waiting) } film: {
                stream.yield(await result(of: order) { stream.yield(.making($0)) })
                stream.finish()
            }
            stream.onTermination = { reason in if case .cancelled = reason { task.cancel() } }
        }
    }

    private func result(of order: VideoOrder, _ onProgress: @Sendable (Double) -> Void) async -> VideoProgress {
        // A Mac that puts Wisp to sleep would stop in the middle.
        let activity = ProcessInfo.processInfo.beginActivity(options: .userInitiatedAllowingIdleSystemSleep, reason: "Making a video")
        defer { ProcessInfo.processInfo.endActivity(activity) }
        do {
            return .done(try await make(order, onProgress))
        } catch {
            return Task.isCancelled ? .cancelled : .failed(error.localizedDescription)
        }
    }

    private func make(_ order: VideoOrder, _ onProgress: @Sendable (Double) -> Void) async throws -> URL {
        try Task.checkCancellation()
        guard order.style == .ink else { throw SaveProblem.otherStyle }
        guard order.picture.length > 0 || narration != nil else { throw SaveProblem.nothingMoves }
        onProgress(0)
        let voice = try await narration?()
        let frames = try FilmFrames(order.picture, scale: order.scale, hasCaptions: voice == nil)
        let workshop = try folder.workshop()
        defer { Self.clear(workshop) }
        let file = workshop.appending(path: "film.mp4", directoryHint: .notDirectory)
        try await FilmWriter(frames, FilmTimeline(order, saying: voice), saying: voice, title: order.title, to: file).write(onProgress: onProgress)
        return try folder.take(file, title: order.title, type: "mp4")
    }

    /// macOS clears this place by itself later on, so a problem here is none of the user's.
    private static func clear(_ workshop: URL) {
        do { try FileManager.default.removeItem(at: workshop) } catch {
            Logger(subsystem: "com.valen.wisp", category: "video").error("The workshop of a film stays: \(error.localizedDescription)")
        }
    }
}

/// One film after the other, in the order they were asked for.
private final class FilmQueue: Sendable {
    private struct State {
        var last: Task<Void, Never>?
        var open = 0
    }

    private let state = OSAllocatedUnfairLock(initialState: State())

    /// `onWait` is called when another film is in front. A film that is cancelled still has its turn, in which it only says so.
    func add(onWait: () -> Void, film: @escaping @Sendable () async -> Void) -> Task<Void, Never> {
        state.withLock { state in
            if state.open > 0 { onWait() }
            let before = state.last
            let task = Task(priority: .utility) { [self] in
                await before?.value
                await film()
                self.state.withLock { $0.open -= 1 }
            }
            state = State(last: task, open: state.open + 1)
            return task
        }
    }
}
