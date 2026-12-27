import CoreGraphics
import Foundation
import WispCore

/// Small pictures of sheets, drawn once and away from the main thread. They outlive the window, so opening the shelf again draws nothing
/// that was drawn before.
@MainActor
final class ShelfPictures {
    /// The most that a sheet can take up on the shelf.
    nonisolated static let largest = CGSize(width: 224, height: 146)
    nonisolated static let scale: CGFloat = 2
    /// Some 30 MB. The system takes them back when memory is short.
    private static let mostKept = 60
    /// Laying out a board takes one core for a moment. More at a time would heat up the Mac when a full shelf opens.
    static let mostAtOnce = 2

    /// What the sheets are laid out for. Another room needs other pictures.
    let room: CGSize
    private let known = NSCache<NSString, CGImage>()
    private var drawing = 0
    private var waiting: [CheckedContinuation<Void, Never>] = []

    init(room: CGSize) {
        self.room = room
        known.countLimit = Self.mostKept
    }

    func known(_ entry: ShelfEntry) -> CGImage? { known.object(forKey: Self.name(of: entry)) }

    /// Nil when there is nothing on the board that could be drawn, or when nobody waits for it any more.
    func picture(of entry: ShelfEntry) async -> CGImage? {
        if let picture = known(entry) { return picture }
        await takeTurn()
        defer { endTurn() }
        // A sheet that was scrolled past needs no picture, and the same one may have been drawn meanwhile.
        if Task.isCancelled { return nil }
        if let picture = known(entry) { return picture }
        let room = room
        let picture = await Task.detached(priority: .userInitiated) { Self.draw(entry, in: room) }.value
        if let picture { known.setObject(picture, forKey: Self.name(of: entry)) }
        return picture
    }

    private nonisolated static func draw(_ entry: ShelfEntry, in room: CGSize) -> CGImage? {
        let board = entry.board
        guard board.hasContent else { return nil }
        let (laidOut, paper) = BoardSizing.sheet(of: board, in: BoardRoom(on: room))
        let fit = min(largest.width / paper.width, largest.height / paper.height)
        return try? BoardExport.image(of: laidOut, on: paper, scale: fit * scale)  // the shelf shows an empty sheet then
    }

    // MARK: - One after the other

    private func takeTurn() async {
        guard drawing >= Self.mostAtOnce else { return drawing += 1 }
        await withCheckedContinuation { waiting += [$0] }  // whoever ends its turn hands it over
    }

    private func endTurn() {
        guard let next = waiting.first else { return drawing -= 1 }
        waiting = Array(waiting.dropFirst())
        next.resume()
    }

    private static func name(of entry: ShelfEntry) -> NSString { "\(entry.id) \(entry.date.timeIntervalSince1970)" as NSString }
}
