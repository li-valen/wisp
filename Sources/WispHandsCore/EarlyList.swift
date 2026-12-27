/// The list of the front window, read ahead of time, together with the pictures. A question takes what is here by then and never waits
/// for it: most questions need no step.
@MainActor
final class EarlyList {
    let start = ContinuousClock.now
    /// Nil until it was read.
    private(set) var list: ElementList?
    private var reading: Task<Void, Never>?

    /// What cannot be read gives no list. A step that needs one finds out why by itself.
    init(_ read: @escaping @Sendable () async throws -> ElementList) {
        reading = Task {
            do { list = try await read() } catch { list = .nothing }
        }
    }

    /// The app that was in front, for a step that has to know. By the time Claude wrote one, the list is mostly here.
    func app() async -> FrontApp? {
        await reading?.value
        return list?.app
    }
}
