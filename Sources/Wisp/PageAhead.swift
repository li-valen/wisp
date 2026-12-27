import Foundation
import WispCore
import WispHandsCore

/// The web page that was in front at the moment of a question, wherever the person has gone since. It is read once, and only if somebody
/// asks for it, so other questions cost nothing.
@MainActor
final class PageAhead {
    private let pages: any PageReading
    private let owner: PageOwner
    private var reading: Task<PageNote, Never>?

    init(_ pages: any PageReading, of owner: PageOwner) { (self.pages, self.owner) = (pages, owner) }

    /// Nil if there is no page that can be read. Then the question is one like any other.
    func note() async -> String? {
        let task = reading ?? Task { [pages, owner] in await pages.read(.text, of: owner, at: nil) }
        reading = task
        let note = await task.value
        return note.hasPage ? note.text : nil
    }
}

extension AppState {
    /// "Summarize this page" brings the page along, so that Claude does not have to ask for it first. Nil for every other question, at once.
    /// If something was circled, or the pointer is on a board, "this" means that. Changes nothing, so an early question can use it, too.
    func pageNote(
        for question: String, in page: PageAhead?, marked: Traced, pointingAt pointedAt: OpenBoard?, check: String?
    ) async throws -> String? {
        guard let page, check == nil, marked.items.isEmpty, pointedAt == nil, PageWords.wantsPage(question),
              LaTeXWords.wish(in: question) == nil else { return nil }
        let note = await page.note()
        try Task.checkCancellation()
        return note
    }
}

extension SettingsTold {
    /// Outlasts a restart, or Wisp would bring it up again every day.
    static func saved(in defaults: UserDefaults) -> SettingsTold {
        nonisolated(unsafe) let store = defaults  // any thread may use it
        return SettingsTold(count: { store.integer(forKey: name($0)) }, note: { store.set($1, forKey: name($0)) })
    }

    private static func name(_ key: String) -> String { "toldAbout \(key)" }
}
