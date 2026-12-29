import WispHandsCore

/// Takes the pictures of a task: the camera does until the live view has its first frame, the live view from then on, and the camera
/// again if that fails. Nobody ever waits for the live view to begin. The app keeps one of these.
///
/// macOS shows that the screen is being shared for as long as something is watched, so that begins with the first step of a task and
/// not before, and it ends with the task. An answer without steps never gets here.
@MainActor
public final class LiveEyes: PictureTaking {
    public let parts: LiveParts
    /// Called when the live view ends by itself, with the reason. The camera goes on then, except after `.endedByUser`: whoever ends the
    /// recording in the menu bar wants the task to stop.
    public var onTrouble: (LiveFeedError) -> Void = { _ in }
    /// Whether something is open that no picture may show. The live view knows only what was open when it began, so the camera takes the picture then.
    public var hasToHide: () async -> Bool = { false }
    private let camera: any PictureTaking
    /// The hands' screens, by the numbers that Claude uses.
    private let screens: @MainActor () -> [ScreenFrame]
    private var task: LiveTask?
    /// Whether the first frame is there. Until then everything goes as it does without this.
    public private(set) var isLive = false

    public init(parts: LiveParts, camera: any PictureTaking, screens: @escaping @MainActor () -> [ScreenFrame]) {
        (self.parts, self.camera, self.screens) = (parts, camera, screens)
    }

    /// Whether the screens are being watched, or about to be.
    public var isWatching: Bool { task != nil }

    // MARK: - From the first step to the end of the task

    /// An answer begins. Returns its number, for `end`.
    public func begin(memory: PictureMemory) -> Int { parts.begin(memory: memory) }

    /// The first step is about to be done. Returns at once.
    public func watch() {
        guard task == nil else { return }
        let new = parts.watch()
        task = new
        Task {
            do {
                try await new.open(on: screens())
                if new === task { isLive = true }
            } catch { lose(new, because: error) }
        }
    }

    /// Nothing is watched any more from here on. Whatever comes after this is done without.
    public func stop() {
        guard let task else { return }
        (self.task, isLive) = (nil, false)
        Task { await task.end() }
    }

    /// The answer is over, and everything that was known of the screens goes with it.
    public func end(_ answer: Int) {
        if answer == task?.answer { stop() }
        Task { await parts.end(answer) }
    }

    // MARK: - Pictures

    public func pictures(of screen: Int?) async throws -> [HandsPicture] {
        guard isLive, let task, await !hasToHide() else { return try await camera.pictures(of: screen) }
        do { return try await parts.gate.pictures(of: screen) } catch {
            // Whoever was stopped must not end what belongs to the next task.
            try Task.checkCancellation()
            lose(task, because: error)
            if error as? LiveFeedError == .endedByUser { throw CancellationError() }
            return try await camera.pictures(of: screen)
        }
    }

    /// The live view shows whole screens, so this is the camera's. Whatever is known of the screen is not what Claude sees then, and the next live
    /// picture is a whole one again.
    public func pictures(of screen: Int, only window: Int) async throws -> [HandsPicture] {
        try await camera.pictures(of: screen, only: window)
    }

    public func isStillAllowed() async throws {
        guard isLive, let task else { return }
        do { _ = try parts.feed.allDisplays() } catch {
            lose(task, because: error)
            if error as? LiveFeedError == .endedByUser { throw CancellationError() }
        }
    }

    /// Does nothing if it was stopped already.
    private func lose(_ lost: LiveTask, because error: any Error) {
        guard lost === task else { return }
        stop()
        if let problem = error as? LiveFeedError { onTrouble(problem) }
    }
}
