/// The list of the front window, read ahead of time, together with the pictures. A question takes what is here by then and never waits
/// for it: most questions need no step. What the numbers of any other list mean does not change with it, until a question is asked with it.
@MainActor
public final class EarlyList {
    /// Nil until it was read.
    private(set) var list: ElementList? { didSet { write() } }
    /// Where the pictures of the question are. Known a little later than the list, or a little earlier.
    public var screens: [ScreenFrame]? { didSet { write() } }
    private var written: WrittenList?
    private var reading: Task<Void, Never>?

    /// What cannot be read gives no list. A step that needs one finds out why by itself.
    init(_ read: @escaping @Sendable () async throws -> ElementList) {
        reading = Task {
            do { list = try await read() } catch { list = .nothing }
        }
    }

    /// Returns once the list is here, or after this time. For an early request, which has the time, and to compare two lists.
    public func isRead(within limit: Duration) async {
        guard list == nil, let reading else { return }
        let patience = Task { try await Task.sleep(for: limit) }
        // Whichever ends first. The list itself goes on being read.
        let done = Task {
            await reading.value
            patience.cancel()
        }
        _ = await patience.result
        done.cancel()
    }

    /// The app and window that it is about. Nil if it is not here by then.
    public func app(within limit: Duration) async -> FrontApp? {
        await isRead(within: limit)
        return list?.app
    }

    /// The first look of a question with these pictures, as far as the list is here.
    func look(with pictures: [HandsPicture], takenAt: ContinuousClock.Instant = .now) -> ScreenLook {
        let screens = pictures.map(\.screen)
        var look = ScreenLook(pictures: pictures, screens: screens, list: list ?? .nothing, takenAt: takenAt)
        look.written = written(on: screens)
        return look
    }

    /// All of it, for a step that has to know what was in front. By the time Claude wrote one, the list is mostly here.
    func finished() async -> ElementList {
        await reading?.value
        return list ?? .nothing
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
