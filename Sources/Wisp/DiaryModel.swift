import Combine
import Foundation
import WispCore

/// What the window with the questions shows, and what its keys and buttons do. It knows no window, so tests can use it.
@MainActor
final class DiaryModel: ObservableObject {
    struct Day: Equatable, Identifiable {
        let id: Date
        let title: String
        let entries: [DiaryEntry]
    }

    @Published var search = "" { didSet { if search != oldValue { selection = nil } } }
    /// The newest first, the days and the questions alike.
    @Published private(set) var days: [Day] = []
    /// The question with the ring.
    @Published private(set) var selection: DiaryEntry?
    /// Those that show all of their answer and their steps.
    @Published private var opened: Set<DiaryEntry.ID> = []
    /// Whether all questions are about to be deleted.
    @Published var isConfirming = false

    let diary: Diary
    var onAsk: (String) -> Void = { _ in }
    var onClose: () -> Void = {}

    private let clipboard: Clipboard
    private var changes: Set<AnyCancellable> = []

    init(state: AppState) {
        (diary, clipboard) = (state.diary, state.clipboard)
        diary.$book.combineLatest($search).sink { [weak self] book, search in
            self?.days = Self.days(of: book.entries.filter { $0.matches(search) })
        }.store(in: &changes)
        diary.objectWillChange.sink { [weak self] in self?.objectWillChange.send() }.store(in: &changes)
    }

    static func days(of entries: [DiaryEntry], now: Date = .now, calendar: Calendar = .current) -> [Day] {
        let byDay = Dictionary(grouping: entries.reversed()) { calendar.startOfDay(for: $0.date) }
        return byDay.keys.sorted(by: >).map { day in
            Day(id: day, title: ShelfModel.title(of: day, now: now, calendar: calendar), entries: byDay[day] ?? [])
        }
    }

    // MARK: - Keys

    /// Returns false for a key that belongs to the search field.
    func handle(_ key: ShelfModel.Key) -> Bool {
        let entries = days.flatMap(\.entries)
        let index = entries.firstIndex { $0.id == selection?.id }
        switch key {
        case .close: if isConfirming { isConfirming = false } else { onClose() }
        case .open: if !isConfirming, let entry = selection ?? (search.isEmpty ? nil : entries.first) { ask(entry) }
        case .up: selection = index.flatMap { $0 > 0 ? entries[$0 - 1] : nil }
        case .down: selection = index.map { entries[min($0 + 1, entries.count - 1)] } ?? entries.first
        case .left, .right:
            guard let selection else { return false }
            if isOpen(selection) != (key == .right) { toggle(selection) }
        }
        return true
    }

    // MARK: - What can be done with a question

    /// Puts it into the question field, where it can be changed before it goes out.
    func ask(_ entry: DiaryEntry) { onAsk(entry.question) }

    func isOpen(_ entry: DiaryEntry) -> Bool { opened.contains(entry.id) }
    func toggle(_ entry: DiaryEntry) { opened = opened.symmetricDifference([entry.id]) }

    /// Copies the question with its answer and its steps. False when the clipboard did not take it.
    func copy(_ entry: DiaryEntry) -> Bool { clipboard.write(entry.log()) }

    func delete(_ entry: DiaryEntry) {
        if selection?.id == entry.id { selection = nil }
        diary.delete(entry.id)
        isConfirming = false
    }

    /// What can be put back, in words.
    var deleted: String? { diary.deleted.isEmpty ? nil : "\(diary.deleted.count) deleted." }

    func undo() { diary.undoDeleting() }

    func deleteAll() {
        diary.removeAll()
        (isConfirming, search) = (false, "")
    }
}

/// What Wisp calls its list of questions.
@MainActor
enum DiaryWording {
    nonisolated static func count(_ count: Int) -> String {
        switch count {
        case 0: "No questions"
        case 1: "1 question"
        default: "\(count) questions"
        }
    }

    /// Under the switch in the panel. It is one line in every state, so the panel keeps its height.
    static func note(for diary: Diary) -> String {
        guard diary.isOn else { return "Wisp forgets them when it quits." }
        return diary.book.entries.isEmpty ? "None kept yet." : "\(diary.book.entries.count) kept on this Mac."
    }

    /// Before the switch goes off. Without a question there is a file that could not be read.
    static func warning(_ count: Int) -> String { count == 0 ? "Delete what is there?" : "Delete \(Self.count(count))?" }

    /// Before the list is emptied.
    static func clearing(_ count: Int, unreadable: Int) -> String {
        let questions = count == 0 ? nil : count == 1 ? "this question" : "all \(Self.count(count))"
        let files = unreadable == 0 ? nil : unreadable == 1 ? "the file that could not be read" : "the \(unreadable) files that could not be read"
        return "Delete \([questions, files].compactMap { $0 }.joined(separator: " and "))? \(count + unreadable == 1 ? "It" : "They") cannot be brought back."
    }
}
