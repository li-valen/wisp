/// Whether the fields of a form hold what was typed into them, so that Claude need not look only to see that: a second and a half less for each form.
struct FilledFields {
    /// What a list says of a field may be cut off.
    private static let longest = ElementFacts.textLimit
    private var texts: [ElementID: String] = [:]

    var isEmpty: Bool { texts.isEmpty }

    /// Only for fields of one line, and for as long as nothing else was done: a message is gone from its field once it is sent.
    mutating func note(_ command: HandCommand, in context: ActionContext) {
        if case let .type(text, .element(id)?) = command, let kind = context.kind, [.field, .search, .combo, .popup].contains(kind), !text.contains(where: { $0.isNewline || $0 == "\t" }) {
            texts[id] = text
        } else if command.mayBringSomethingUp, ![.checkbox, .radio, .switch].contains(context.kind) {
            texts = [:]
        }
    }

    /// Whether one of them says something else. One that is not in the list, or a pop-up that says nothing, is no sign of that.
    func differ(in list: ElementList) -> Bool {
        list.elements.contains { element in
            guard let text = texts[element.id] else { return false }
            if element.value == nil, element.kind == .popup { return false }
            return !Self.holds(Self.plain(element.value ?? ""), Self.plain(text))
        }
    }

    /// Pages write numbers and dates their own way, and add to what they complete.
    private static func holds(_ value: String, _ text: String) -> Bool { value.contains(text) || value.count >= longest && text.hasPrefix(value) }
    private static func plain(_ text: String) -> String { text.lowercased().filter { $0.isLetter || $0.isNumber } }
}

extension StepRunner {
    private static let looksAtFields = 4
    private static let betweenLooksAtFields: Duration = .milliseconds(60)

    /// Call it before a task counts as done. Some apps take a moment to say what a field holds.
    func hasLostWhatItTyped() async throws -> Bool {
        guard !filled.isEmpty else { return false }
        for look in 1...Self.looksAtFields {
            try checkGate()
            if !filled.differ(in: try await parts.listing.preview(isNew: false)) { return false }
            if look < Self.looksAtFields { try await Task.sleep(for: Self.betweenLooksAtFields) }
        }
        return true
    }
}
