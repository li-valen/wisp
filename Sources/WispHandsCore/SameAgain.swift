/// Notices that Claude goes round in circles: the same steps as in the reply before, and the screen after them is what it was before them. Nobody else would
/// notice: each step works, so it is no failure, and a task may take thirty looks.
struct SameAgain {
    private let steps: [HandCommand]
    private let look: ScreenLook?
    /// How often in a row the same steps have changed nothing, after the first time.
    let count: Int

    init() { self.init(steps: [], look: nil, count: 0) }
    private init(steps: [HandCommand], look: ScreenLook?, count: Int) { (self.steps, self.look, self.count) = (steps, look, count) }

    /// - Parameter look: What there is to see after these steps.
    func after(_ steps: [HandCommand], look: ScreenLook) -> SameAgain {
        let isSame = steps == self.steps && !steps.allSatisfy(\.isWait) && self.look.map { Self.shows(look, theSameAs: $0) } ?? false
        return SameAgain(steps: steps, look: look, count: isSame ? count + 1 : 0)
    }

    /// Only a picture shows that a text has moved, so without one nobody can say.
    private static func shows(_ look: ScreenLook, theSameAs other: ScreenLook) -> Bool {
        !look.pictures.isEmpty && look.pictures.map(\.jpeg) == other.pictures.map(\.jpeg) && look.list == other.list
    }
}

private extension HandCommand {
    /// A download can take many of them, and nothing has to change meanwhile.
    var isWait: Bool { if case .wait = self { true } else { false } }
}
