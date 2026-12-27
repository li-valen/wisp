/// The list of the front window, read ahead of time, together with the pictures. A question takes what is here by then and never waits
/// for it: most questions need no step.
@MainActor
final class EarlyList {
    let start = ContinuousClock.now
    /// Nil until it was read.
    private(set) var list: ElementList? { didSet { write() } }
    /// Where the pictures of the question are. Known a little later than the list, or a little earlier.
    var screens: [ScreenFrame]? { didSet { write() } }
    private var written: WrittenList?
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

    /// What Claude gets of it, if it is ready for pictures of these screens.
    func written(on screens: [ScreenFrame]) -> WrittenList? { written?.screens == screens ? written : nil }

    /// Writing takes a part of a millisecond, too, and there is time for it while the words are still being recognized.
    private func write() {
        guard let list, let screens else { return }
        Task { written = await Task.detached(priority: .userInitiated) { WrittenList(list, on: screens) }.value }
    }
}

/// A list as text. The places in it are pixels of the pictures of these screens.
struct WrittenList: Sendable {
    let screens: [ScreenFrame]
    let text: String?

    init(_ list: ElementList, on screens: [ScreenFrame]) {
        self.screens = screens
        text = HandsPrompt.controls(list, on: screens)
    }
}
