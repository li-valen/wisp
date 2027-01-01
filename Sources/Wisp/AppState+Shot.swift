import CoreGraphics
import Foundation
import WispCore
import WispHandsCore

/// A screenshot for the person: to the clipboard and into the folder for pictures. It never goes to Claude or anywhere else.
extension AppState {
    static let wordsForShot = "Copied and saved."
    static let wordsForKeptOut = "Passwords stay out, so I took no picture."
    static let wordsForNoPicture = "The picture could not be made."
    private static let mostShotNumbers = 10_000, mostWaits = 20, wait: Duration = .milliseconds(50)

    /// The camera in the panel, which closes first. Nothing that is going on stops for it.
    func shootFromPanel() {
        onCommand?()
        Task {
            do { showNews(try await takeShot(ShotWish(), circled: nil).words) } catch { showNews(error.localizedDescription) }
        }
    }

    /// - Parameter circled: In AppKit global coordinates.
    func takeShot(_ wish: ShotWish, circled: CGRect?) async throws -> InstantHands.News {
        if wish.delay > 0 { try await pause(for: .seconds(wish.delay)) }
        guard let take = camera.snapshot else { return .says(Self.wordsForNoPicture) }
        let place = try await placeForShot(), front = await instant.tools?.listing.inFront()
        if let front, LeftOutApps.contains(front.bundleID) { return .says(Self.wordsForKeptOut) }
        let area = wish.subject == .this ? circled : nil
        let snapshot: Snapshot
        do { snapshot = try await take(request(for: wish, area: area, in: place)) } catch is LeftOutWindow { return .says(Self.wordsForKeptOut) }
        let isWhole = snapshot.display != nil && area == nil
        let names = snapshot.display == nil ? [snapshot.app, snapshot.title] : isWhole ? [] : [front?.name ?? "", front?.window ?? ""]
        guard let png = await Self.png(of: snapshot, area: area, isPlain: wish.isPlain) else { return .says(Self.wordsForNoPicture) }
        return await keep(png, called: Self.title(of: names), withMarks: wish.withMarks)
    }

    private func request(for wish: ShotWish, area: CGRect?, in place: FrontPlace?) -> SnapshotRequest {
        let pointer = camera.pointer()
        if let area { return .display(CGPoint(x: area.midX, y: area.midY)) }
        // A board of Wisp's own is not in any picture, and the desktop has no window.
        let isOnBoard = drawings.boards.contains { $0.frame.contains(pointer) }
        guard wish.subject != .screen, !isOnBoard, let place else { return .display(pointer) }
        return .window(number: place.window, pid: place.app)
    }

    /// Whoever types it, or clicks the camera, has Wisp's panel in front until that is gone.
    private func placeForShot() async throws -> FrontPlace? {
        for _ in 0 ..< Self.mostWaits {
            if let place = frontPlace { return place }
            try await pause(for: Self.wait)
        }
        return frontPlace
    }

    private nonisolated static func png(of snapshot: Snapshot, area: CGRect?, isPlain: Bool) async -> Data? {
        let picture: CGImage? = if let display = snapshot.display {
            area.map { ShotPicture.part($0, of: snapshot.image, showing: display, scale: snapshot.scale) } ?? snapshot.image
        } else {
            isPlain ? snapshot.image : ShotPicture.framed(snapshot.image, scale: snapshot.scale)
        }
        return picture.flatMap { ShotPicture.png($0, scale: snapshot.scale) }
    }

    /// "Notes – Groceries". Only once if the window is called after its app.
    nonisolated static func title(of names: [String]) -> String {
        let said = names.filter { !$0.isEmpty }.reduce([String]()) { $0.contains($1) ? $0 : $0 + [$1] }
        return said.isEmpty ? "Screenshot" : said.joined(separator: " – ")
    }

    private func keep(_ png: Data, called title: String, withMarks: Bool) async -> InstantHands.News {
        let isCopied = clipboard.write(png: png)
        let folder = boardFolder
        let problem = await Task.detached(priority: .userInitiated) { Self.save(png, called: title, in: folder) }.value
        if let problem { return .says(isCopied ? "Copied, but not saved. \(problem)" : "Not saved. \(problem)") }
        guard isCopied else { return .says("Saved, but not copied.") }
        cues.play(.shutter)
        return .shows(withMarks ? "\(Self.wordsForShot) My marks are left out." : Self.wordsForShot)
    }

    /// Nil when it is there. It never takes the place of another file.
    private nonisolated static func save(_ png: Data, called title: String, in folder: URL) -> String? {
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            for number in 1 ... mostShotNumbers {
                let name = ShelfFile.name(title: title, date: Date(), type: "png", number: number)
                do {
                    try png.write(to: folder.appending(path: name, directoryHint: .notDirectory), options: .withoutOverwriting)
                    return nil
                } catch CocoaError.fileWriteFileExists {
                    continue
                }
            }
            return "There are too many files with this name."
        } catch {
            return error.localizedDescription
        }
    }
}
