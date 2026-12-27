extension ElementReader {
    /// Like `read`, but the numbers, names and neighbours that `aim` goes by stay as they are. For a look in the middle of a
    /// reply, which Claude does not get.
    public func peek() async throws -> ElementList { try await preview(isNew: false) }
}
