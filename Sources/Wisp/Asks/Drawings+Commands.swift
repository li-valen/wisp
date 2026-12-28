import WispCanvas

extension Drawings {
    /// The commands that stand on open boards of text. They are shown and never spoken, so the conversation has nothing of them.
    var commands: [String] { boards.flatMap { $0.page?.cards ?? [] } }
}
