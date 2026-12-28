import WispCanvas

extension Drawings {
    /// The commands that stand on open boards of text. They are shown and never spoken, so the conversation has nothing of them. Whatever stands on a board of
    /// a guest was not shown to the person, or "do it for me" would let it through.
    var commands: [String] { boards.filter { !drawnForGuests.contains($0.id) && !isOfGuest($0) }.flatMap { $0.page?.cards ?? [] } }
}
