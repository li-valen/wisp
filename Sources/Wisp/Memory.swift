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
    /// What "forget that" means: what was kept last, as long as Claude has said nothing since.
    private(set) var last: (place: Remembered.Place, conversation: Conversation)?

    private let file: URL?
    /// Made anew for each sentence, because apps come and go.
    private let apps: () -> AppNames

    /// Without a file nothing is written, and without apps none is ever looked up, which is what tests get unless they say otherwise.
    init(file: URL? = nil, apps: @escaping () -> AppNames = { AppNames(named: { _ in nil }, inFront: { nil }) }) {
        (self.file, self.apps) = (file, apps)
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

    // MARK: - Changing

    func keep(_ text: String, in app: KnownApp?, after conversation: Conversation) throws {
        try change(to: try kept.keeping(text, in: app))
        let name = app.flatMap { app in kept.apps.first { $0.app.isSame(as: app) }?.app.name }
        let written = Remembered.written(text)
        last = (name.map { .note(written, app: $0) } ?? .fact(written), conversation)
    }

    func forget(_ places: Set<Remembered.Place>) throws { try change(to: kept.without(places), listing: listed) }

    /// Undoes crossing it off, in its old place.
    func bringBack(_ place: Remembered.Place) throws {
        let others = Set(listed.places.filter { $0 != place && isCrossedOff($0) })
        try change(to: listed.without(others), listing: listed)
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
