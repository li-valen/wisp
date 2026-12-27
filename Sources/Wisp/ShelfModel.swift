import AppKit
import Combine
import WispCore

/// What the shelf shows, and what its keys and buttons do. It knows no window, so tests can use it.
@MainActor
final class ShelfModel: ObservableObject {
    /// The sheets of one day, in rows as they stand on the shelf.
    struct Day: Equatable, Identifiable {
        let id: Date
        let title: String
        let rows: [[ShelfEntry]]
    }

    enum Key: Equatable { case up, down, left, right, open, close }

    static let columns = 3

    @Published var search: String { didSet { if search != oldValue { selected = nil } } }
    @Published private(set) var days: [Day] = []
    @Published private(set) var selected: ShelfEntry.ID?
    /// Whether all boards are about to be deleted.
    @Published var isConfirming = false
    /// The sheet that was deleted last, which can still be put back.
    @Published private(set) var deleted: ShelfEntry?
    @Published private(set) var problem: String?

    let shelf: BoardShelf
    let pictures: ShelfPictures
    var onClose: () -> Void = {}

    private let state: AppState
    private var changes: Set<AnyCancellable> = []

    init(state: AppState, search: String = "") {
        self.state = state
        self.search = search
        shelf = state.shelf
        pictures = ShelfPictures(room: state.drawings.room)
        shelf.$entries.combineLatest($search).sink { [weak self] entries, search in
            self?.days = Self.days(of: entries.filter { $0.matches(search) })
        }.store(in: &changes)
        shelf.objectWillChange.sink { [weak self] in self?.objectWillChange.send() }.store(in: &changes)
    }

    var isKeeping: Bool { Switch.boards.isOn(in: state.defaults) }

    // MARK: - Days

    static func days(of entries: [ShelfEntry], now: Date = .now, calendar: Calendar = .current) -> [Day] {
        let byDay = Dictionary(grouping: entries) { calendar.startOfDay(for: $0.date) }
        return byDay.keys.sorted(by: >).map { day in
            let sheets = byDay[day] ?? []
            let rows = stride(from: 0, to: sheets.count, by: columns).map { Array(sheets[$0 ..< min($0 + columns, sheets.count)]) }
            return Day(id: day, title: title(of: day, now: now, calendar: calendar), rows: rows)
        }
    }

    private static func title(of day: Date, now: Date, calendar: Calendar) -> String {
        if calendar.isDate(day, inSameDayAs: now) { return "Today" }
        if let before = calendar.date(byAdding: .day, value: -1, to: now), calendar.isDate(day, inSameDayAs: before) { return "Yesterday" }
        // In English, like everything around it.
        let style = Date.FormatStyle(locale: Locale(identifier: "en_US"), calendar: calendar, timeZone: calendar.timeZone).weekday(.wide).month(.wide).day()
        return day.formatted(calendar.isDate(day, equalTo: now, toGranularity: .year) ? style : style.year())
    }

    // MARK: - Keys

    /// Returns false for a key that belongs to the search field.
    func handle(_ key: Key) -> Bool {
        let rows = days.flatMap(\.rows)
        let row = rows.firstIndex { $0.contains { $0.id == selected } }
        switch key {
        case .close: if isConfirming { isConfirming = false } else { onClose() }
        case .open: if !isConfirming, let entry = chosen(in: rows) { open(entry) }
        case .up: selected = row.flatMap { $0 > 0 ? neighbor(in: rows[$0 - 1], of: rows[$0]) : nil }
        case .down:
            guard let row else { selected = rows.first?.first?.id; break }
            if row + 1 < rows.count { selected = neighbor(in: rows[row + 1], of: rows[row]) }
        case .left, .right:
            // Without a sheet to start from, these move through the words of the search.
            guard selected != nil || search.isEmpty else { return false }
            step(key == .right ? 1 : -1, in: rows.flatMap { $0 })
        }
        return true
    }

    /// The sheet with the ring, or the first one that the search found.
    private func chosen(in rows: [[ShelfEntry]]) -> ShelfEntry? {
        let sheets = rows.flatMap { $0 }
        return sheets.first { $0.id == selected } ?? (search.isEmpty ? nil : sheets.first)
    }

    /// The sheet above or below, or the last one of a row that is shorter.
    private func neighbor(in row: [ShelfEntry], of other: [ShelfEntry]) -> ShelfEntry.ID? {
        let column = other.firstIndex { $0.id == selected } ?? 0
        return row[min(column, row.count - 1)].id
    }

    private func step(_ way: Int, in sheets: [ShelfEntry]) {
        guard let index = sheets.firstIndex(where: { $0.id == selected }) else { return selected = sheets.first?.id }
        if sheets.indices.contains(index + way) { selected = sheets[index + way].id }
    }

    // MARK: - What can be done with a sheet

    /// Puts the board back on the screen. The shelf makes room for it.
    func open(_ entry: ShelfEntry) {
        guard state.reopen(entry) else { return problem = "“\(entry.title)” could not be drawn." }
        onClose()
    }

    func export(_ entry: ShelfEntry, _ way: BoardExport.Way) async -> String? { await state.export(entry, way) }

    func delete(_ entry: ShelfEntry) {
        state.deleteBoard(entry.id)
        (deleted, isConfirming) = (entry, false)
    }

    func undo() {
        if let deleted { shelf.restore(deleted) }
        deleted = nil
    }

    func deleteAll() {
        state.deleteAllBoards()
        (deleted, isConfirming, search) = (nil, false, "")
    }
}

/// Small pictures of sheets, drawn once and away from the main thread.
@MainActor
final class ShelfPictures {
    /// The most that a sheet can take up on the shelf.
    nonisolated static let largest = CGSize(width: 224, height: 146)
    nonisolated static let scale: CGFloat = 2
    private static let mostKept = 120

    private let room: CGSize
    private let known = NSCache<NSString, CGImage>()

    init(room: CGSize) {
        self.room = room
        known.countLimit = Self.mostKept
    }

    func known(_ entry: ShelfEntry) -> CGImage? { known.object(forKey: Self.name(of: entry)) }

    /// Nil when there is nothing on the board that could be drawn.
    func picture(of entry: ShelfEntry) async -> CGImage? {
        if let picture = known(entry) { return picture }
        let room = room
        let picture = await Task.detached(priority: .userInitiated) { () -> CGImage? in
            let board = entry.board
            guard board.hasContent else { return nil }
            let (laidOut, paper) = BoardSizing.sheet(of: board, in: BoardRoom(on: room))
            let fit = min(Self.largest.width / paper.width, Self.largest.height / paper.height)
            return try? BoardExport.image(of: laidOut, on: paper, scale: fit * Self.scale)  // the shelf shows an empty sheet then
        }.value
        if let picture { known.setObject(picture, forKey: Self.name(of: entry)) }
        return picture
    }

    private static func name(of entry: ShelfEntry) -> NSString { "\(entry.id) \(entry.date.timeIntervalSince1970)" as NSString }
}
