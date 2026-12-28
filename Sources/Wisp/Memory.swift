import AppKit
import WispCore
import WispHands
import WispHandsCore

/// What the person told Wisp to remember, in one small file that only they can read. Only their own whole sentence and a click in the panel
/// write here: no answer, no screen and no page ever does. Forget conversation leaves it alone.
///
/// The file is written before anything counts, so that Wisp never says "okay" to something that is gone after a restart.
@MainActor
final class Memory: ObservableObject {
    static let standardFile = URL.applicationSupportDirectory.appending(path: "Wisp/memory.json", directoryHint: .notDirectory)

    /// What counts.
    @Published private(set) var kept = Remembered()
    /// What the panel lists: the same, and what was crossed off since the list was opened, so that nothing moves under the pointer.
    @Published private(set) var listed = Remembered()
    /// Why the file cannot be read, or why the last change could not be written.
    @Published private(set) var problem: String?
    /// False for a file that is damaged or from a later Wisp. It is left alone, and nothing is kept.
    @Published private(set) var isReadable = true
    /// Whether the panel was opened for the list, and has to bring it into sight.
    @Published private(set) var isAskedFor = false
    /// What every question brings along, see `AppState.system`.
    private(set) var instructions = ""
    /// What "forget that" means, until a question goes to Claude: what was kept last, and all of it before and after that.
    private(set) var last: (place: Remembered.Place, before: Remembered, after: Remembered)?
    /// What counted until a moment ago, for "undo that".
    private var earlier: (kept: Remembered, at: Date)?
    /// Later than this, "undo that" is about the app in front.
    private static let undoTime: TimeInterval = 15

    private let file: URL?
    /// Made anew for each sentence, because apps come and go.
    private let apps: () -> AppNames
    private let now: () -> Date

    /// Without a file nothing is written, and without apps none is ever looked up, which is what tests get unless they say otherwise.
    init(file: URL? = nil, apps: @escaping () -> AppNames = { .none }, now: @escaping () -> Date = { .now }) {
        (self.file, self.apps, self.now) = (file, apps, now)
        guard let file, FileManager.default.fileExists(atPath: file.path) else { return }
        do { count(try Remembered(json: try Data(contentsOf: file))) } catch {
            (isReadable, problem) = (false, Trouble.unreadable.errorDescription)
        }
    }

    static var live: Memory { Memory(file: standardFile, apps: { .mac }) }

    enum Trouble: LocalizedError {
        case unreadable, noWriting(String)

        var errorDescription: String? {
            switch self {
            case .unreadable: "I can't read what I kept before. I left the file alone."
            case let .noWriting(reason): "I couldn't write that down. \(reason)"
            }
        }
    }

    // MARK: - Asking

    func wish(in sentence: String) -> RememberWish? { RememberWords.wish(in: sentence, apps: apps()) }

    /// The app that the pictures of a question show in front. Nobody is asked as long as no app has notes.
    func appInFront() -> KnownApp? { kept.apps.isEmpty ? nil : apps().inFront() }

    func isCrossedOff(_ place: Remembered.Place) -> Bool { !kept.places.contains(place) }

    /// "Today is December 27, 2026", as long as something on the list was said on a certain day.
    var today: String? { kept.today(now()) }

    // MARK: - Changing

    /// A name that has to go for a new one stays on the list, crossed off. It may have been the right one.
    func keep(_ text: String, in app: KnownApp?) throws {
        let (before, next) = (kept, try kept.keeping(text, in: app, on: now()))
        guard let place = next.last(in: app) else { return }
        let hasOldName = !before.names(replacedBy: place).isEmpty
        try change(to: next, listing: hasOldName ? before.undoing(place).adding(place) : next)
        last = (place, before, next)
    }

    /// "Forget that." What had to go for it is back, unless something was crossed off by hand meanwhile. Nil when there is nothing to forget.
    func forgetLast() throws -> Remembered.Place? {
        guard let last, !isCrossedOff(last.place) else { return nil }
        try change(to: kept == last.after ? last.before.undoing(last.place) : kept.without([last.place]), listing: listed)
        self.last = nil
        return last.place
    }

    /// A question goes to Claude, or the conversation is over. From now on "that" is something else.
    func movedOn() { (last, earlier) = (nil, nil) }

    var hasJustChanged: Bool { earlier.map { now().timeIntervalSince($0.at) < Self.undoTime } ?? false }

    /// Takes back the last change, whatever it was.
    func undo() throws {
        guard let earlier else { return }
        try change(to: earlier.kept)
        (last, self.earlier) = (nil, nil)
    }

    func forget(_ places: Set<Remembered.Place>) throws { try change(to: kept.without(places), listing: listed) }

    /// Undoes crossing it off, in its old place. There is only one name, so another one goes for it.
    func bringBack(_ place: Remembered.Place) throws {
        let others = Set(listed.places.filter { $0 != place && isCrossedOff($0) })
        try change(to: listed.without(others.union(kept.names(replacedBy: place))), listing: listed)
    }

    /// The list was closed. What was crossed off is now gone from memory, too.
    func closed() {
        if listed != kept { listed = kept }
        shown()
    }

    /// The person wants to see the list.
    func askedFor() { isAskedFor = true }

    /// It is in sight. From here on the panel stays where the person scrolls it.
    func shown() { if isAskedFor { isAskedFor = false } }

    /// Puts the file that cannot be read beside a new one.
    func startOver() {
        guard let file, !isReadable else { return }
        let name = "memory \(Date.now.formatted(.iso8601.year().month().day())) \(UUID().uuidString.prefix(4)).json"
        do {
            try FileManager.default.moveItem(at: file, to: file.deletingLastPathComponent().appending(path: name))
            (isReadable, problem) = (true, nil)
        } catch { problem = Trouble.noWriting(error.localizedDescription).errorDescription }
    }

    var fileToShow: URL? { isReadable ? nil : file }

    private func change(to next: Remembered, listing: Remembered? = nil) throws {
        guard isReadable else { throw Trouble.unreadable }
        do { try write(next) } catch {
            let trouble = Trouble.noWriting(error.localizedDescription)
            problem = trouble.errorDescription
            throw trouble
        }
        earlier = (kept, now())
        count(next, listing: listing)
        if problem != nil { problem = nil }
    }

    private func count(_ next: Remembered, listing: Remembered? = nil) {
        (kept, listed, instructions) = (next, listing ?? next, next.instructions)
    }

    // MARK: - The file

    /// Written beside the old one and put in its place at once, and never readable for anybody else. Nothing kept means no file.
    private func write(_ next: Remembered) throws {
        guard let file else { return }
        let (files, folder) = (FileManager.default, file.deletingLastPathComponent())
        guard !next.isEmpty else {
            do { try files.removeItem(at: file) } catch CocoaError.fileNoSuchFile { return }  // it was never written
            return
        }
        try files.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        let draft = folder.appending(path: ".memory-\(UUID().uuidString)", directoryHint: .notDirectory)
        guard files.createFile(atPath: draft.path, contents: try next.json(), attributes: [.posixPermissions: 0o600]) else {
            throw CocoaError(.fileWriteNoPermission)
        }
        guard rename(draft.path, file.path) == 0 else {
            let reason = POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
            try files.removeItem(at: draft)
            throw reason
        }
    }
}

private extension AppNames {
    /// The apps of this Mac.
    @MainActor static var mac: AppNames {
        let apps = SpokenApps()
        return AppNames(
            named: { name in MainActor.assumeIsolated { apps.app(called: name).map { KnownApp(name: $0.name, bundleID: $0.bundleID) } } },
            inFront: {
                MainActor.assumeIsolated {
                    guard let app = NSWorkspace.shared.frontmostApplication, FrontApp.process(of: app) != nil, let name = app.localizedName else { return nil }
                    return KnownApp(name: name, bundleID: app.bundleIdentifier ?? "")
                }
            }
        )
    }
}
