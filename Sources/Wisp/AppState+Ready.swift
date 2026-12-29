import WispCore

/// "How far is Bergen", "will it rain tonight": the page that always answers such a sentence is opened at once, mostly before the keys are up, and Claude gets the
/// question at the same moment. If it wants that page, its step finds it there, see `ReadyPage`. If not, it stays behind, and nobody hears of it.
extension AppState {
    /// Nil for nearly all questions. Goes by the words alone, so that an early question says the same as the real one.
    private func readyPage(for question: String, check: String? = nil) -> (way: ReadyWay, address: String)? {
        guard door.guest == nil, permissions.accessibility, mayAct(on: question, check: check, latex: nil), let way = ReadyWay(for: question),
              let address = way.address({ defaults.string(forKey: $0.setting) }) else { return nil }
        return (way, address)
    }

    /// While they still talk: nothing may change what they look at.
    func openReady(for soFar: String) {
        if let page = readyPage(for: soFar) { hands.plainTools.opensAhead(page.address, false) }
    }

    /// All of the words are known, and the pictures are taken. The answer may be in front of them already, as on a map, and then that stays.
    func openReady(for question: String, marked: Traced) {
        guard marked.items.isEmpty, let page = readyPage(for: question) else { return }
        hands.plainTools.opensAhead(page.address, frontPlace?.title.map { !page.way.isPerhaps(in: $0) } ?? false)
    }

    func readyNote(for question: String, marked: Traced, check: String?) -> String? {
        guard marked.items.isEmpty, let page = readyPage(for: question, check: check) else { return nil }
        return page.way.note(page.address)
    }
}
