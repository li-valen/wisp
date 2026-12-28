import CoreGraphics
import HeadStartCore
import HeadStartMac
import WispCore
import WispHandsCore

/// A look at the screens for a question: how it is taken, when two of them show the same, and which one counts. Always single
/// pictures of the camera: the live view is for tasks only, because macOS shows a sign for it.
extension EarlyWork {
    /// The pictures of the screens, and what else a question is about at the same moment.
    struct Look: Sendable {
        let screens: [CapturedScreen]
        /// The controls of the front window. May still be on its way.
        let list: EarlyList
        /// What was circled. Always nothing before the release: a question with a circle never goes out early.
        var marked = Traced.nothing
        /// The open board that was circled last, or that the pointer is on.
        var pointedAt: OpenBoard?
        /// What was there before an app came forward for this question.
        var covered: CoveredScreen?
        /// The web page in front. Not read yet, unless the question is about all of it.
        var page: PageAhead?
    }

    /// Takes single pictures, as for every question. They are only looked at here: macOS already has the permission, and if it does not,
    /// the question itself finds out and says so.
    func look() async throws -> Look {
        guard let state else { throw CancellationError() }
        let list = state.hands.peek(), page = state.hands.pageAhead(seenIn: list), app = state.memory.appInFront()
        let screens = try await camera.capture(found: displays, isPointing: !state.drawings.isPointerOnPanel).map(\.withOneSharpPicture).inFront(app)
        list.screens = Hands.frames(of: screens)
        return Look(screens: screens, list: list, pointedAt: state.drawings.boardAtPointer, covered: covered, page: page)
    }

    /// Whether nothing has changed by itself, such as a page that finished loading. Anything smaller than about a word is missed here,
    /// but the lists of controls are compared as well.
    func showsSame(_ earlier: Look, _ later: Look) async -> Bool {
        let (earlier, later) = (earlier.screens, later.screens)
        guard earlier.map(\.displayFrame) == later.map(\.displayFrame) else { return false }
        return await ScreenSketch.areAlike(earlier.map(\.image.jpeg), later.map(\.image.jpeg))
    }

    /// The answer is about this look, so from now on a step means the controls in its list.
    func adopt(_ look: Look) async { state?.hands.use(look.list) }
}

extension CapturedScreen {
    /// Hands out the same sharp picture every time. The question that is asked in the end is then the very one that was asked early.
    var withOneSharpPicture: CapturedScreen {
        guard let takeSharp else { return self }
        let picture = OnePicture(take: takeSharp)
        var next = self
        next.takeSharp = { try await picture.taken(upTo: $0) }
        return next
    }
}

/// A picture that is taken once.
private actor OnePicture {
    private let take: Shot.Sharp
    private var taking: Task<CGImage, Error>?

    init(take: @escaping Shot.Sharp) { self.take = take }

    func taken(upTo edge: Int) async throws -> CGImage {
        let task = taking ?? Task { [take] in try await take(edge) }
        taking = task
        return try await task.value
    }
}
