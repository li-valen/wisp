import Foundation
import WispCore
import WispHandsCore

/// The web page that was in front at the moment of a question. It is read once, and only if somebody asks for it, so other questions cost
/// nothing. If they have gone to another page or tab before that, nothing is read.
@MainActor
final class PageAhead {
    private let pages: any PageReading
    private let process: PageOwner
    /// The app and the window that they saw. Nil when that is not known in time.
    private let app: @MainActor () async -> WispHandsCore.FrontApp?
    private var reading: Task<PageNote, Never>?

    init(_ pages: any PageReading, of process: PageOwner, seenAs app: @escaping @MainActor () async -> WispHandsCore.FrontApp?) {
        (self.pages, self.process, self.app) = (pages, process, app)
    }

    func owner() async -> PageOwner { await app().map(PageOwner.app) ?? process }

    /// Nil if there is no page that can be read. Then the question is one like any other.
    func note() async -> PageNote? {
        while !Task.isCancelled {
            let task = reading ?? Task { [pages] in await pages.read(.text, of: await owner(), at: nil, mayAsk: false) }
            reading = task
            // Whoever is stopped does not leave it running.
            let note = await withTaskCancellationHandler { await task.value } onCancel: { task.cancel() }
            guard task.isCancelled else { return note.hasPage ? note : nil }
            if reading == task { reading = nil }  // somebody else was stopped while it was read for both
        }
        return nil
    }
}

extension PageAhead: Equatable {
    nonisolated static func == (one: PageAhead, other: PageAhead) -> Bool { one === other }
}

extension PageStart {
    /// - Parameters:
    ///   - behind: The page that an app covers which came forward for this question.
    ///   - inFront: The one of the app in front.
    @MainActor
    init(_ words: String, given: PageNote?, behind: PageAhead?, inFront: PageAhead?) {
        self.init(words, given: given) {
            var owners: [PageOwner] = []
            for page in [behind, inFront].compactMap({ $0 }) { owners.append(await page.owner()) }
            return owners
        }
    }
}

extension AppState {
    /// "Summarize this page" brings the page along, so that Claude does not have to ask for it first. Nil for every other question, at once.
    /// If something was circled, or the pointer is on a board, "this" means that. If Wisp has brought an app forward for the question, "this
    /// page" is mostly what that app covers. Changes nothing, so an early question can use it, too.
    func pageNote(
        for question: String, in page: PageAhead?, covered: CoveredScreen?, marked: Traced, pointingAt pointedAt: OpenBoard?, check: String?
    ) async throws -> PageNote? {
        guard check == nil, marked.items.isEmpty, pointedAt == nil, PageWords.wantsPage(question), LaTeXWords.wish(in: question) == nil else { return nil }
        for page in [covered?.page, page].compactMap({ $0 }) {
            let note = await page.note()
            try Task.checkCancellation()
            if let note { return note }
        }
        return nil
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
