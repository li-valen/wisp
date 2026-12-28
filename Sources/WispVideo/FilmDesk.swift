import Combine
import Foundation
import WispVisuals

/// The films that are being made, for the boards on the screen. A film belongs to the board whose id its order has.
@MainActor
public final class FilmDesk: ObservableObject {
    /// By the id of the order. A result stays here for a moment, and a film that was cancelled is gone at once.
    @Published public private(set) var films: [UUID: VideoProgress] = [:]
    /// Called with a result, to say it aloud for VoiceOver.
    public var onEnd: ((UUID, VideoProgress) -> Void)?

    /// Long enough to read it and to go to the file.
    private let shownFor: Duration
    private var tasks: [UUID: Task<Void, Never>] = [:]

    public init(shownFor: Duration = .seconds(10)) { self.shownFor = shownFor }

    public func isMaking(_ id: UUID) -> Bool {
        switch films[id] {
        case .waiting, .making: return true
        case .done, .failed, .cancelled, nil: return false
        }
    }

    /// Does nothing while the same board is being filmed.
    public func make(_ order: VideoOrder, with maker: any VideoMaker) {
        guard !isMaking(order.id) else { return }
        tasks[order.id]?.cancel()
        show(.making(0), for: order.id)
        tasks = tasks.merging([order.id: Task { [weak self] in await self?.follow(maker.progress(of: order), order.id) }]) { $1 }
    }

    /// Ends the film of a board, or takes its result away.
    public func cancel(_ id: UUID) {
        tasks[id]?.cancel()
        tasks = tasks.filter { $0.key != id }
        films = films.filter { $0.key != id }
    }

    private func follow(_ progress: AsyncStream<VideoProgress>, _ id: UUID) async {
        for await next in progress where !Task.isCancelled { show(next, for: id) }
        guard !Task.isCancelled else { return }
        if isMaking(id) { show(.failed("The video could not be made."), for: id) }
        if let end = films[id] { onEnd?(id, end) }
        // Only a newer film or `cancel` ends this early, and both have done the rest.
        do { try await Task.sleep(for: shownFor) } catch { return }
        cancel(id)
    }

    private func show(_ progress: VideoProgress, for id: UUID) { films = films.merging([id: progress]) { $1 } }
}
