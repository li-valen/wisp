import CoreGraphics
import Foundation
@testable import WispHandsCore

/// A page that is made up. Notes how often it was read, and can change with each time.
final class NotedPages: PageReading, @unchecked Sendable {
    private let lock = NSLock()
    private var notes: [PageWish] = []
    private var texts: [String]
    private let hasPage: Bool

    init(_ texts: String..., hasPage: Bool = true) { (self.texts, self.hasPage) = (texts, hasPage) }

    var asked: [PageWish] { lock.withLock { notes } }

    func read(_ wish: PageWish, of owner: PageOwner, at place: CGPoint?) -> PageNote {
        lock.withLock {
            notes.append(wish)
            guard hasPage, let text = texts.first else { return .noPage }
            if texts.count > 1 { texts.removeFirst() }
            return PageNote(text: text, remarks: [])
        }
    }
}
