import Foundation
import WispCanvas

/// Keeps what is the same in every frame of a play and takes long to make. Safe on any thread.
final class Shelf<Key: Hashable & Sendable, Value: Sendable>: @unchecked Sendable {
    private let lock = NSLock()
    private let most: Int
    private var values: [Key: Value] = [:]

    init(most: Int) { self.most = most }

    func value(_ key: Key, _ make: () -> Value) -> Value {
        lock.lock()
        let known = values[key]
        lock.unlock()
        if let known { return known }
        let value = make()
        lock.lock()
        defer { lock.unlock() }
        if values.count >= most { values = [:] }
        values[key] = value
        return value
    }
}

/// Words that a painter writes itself, set in type once.
enum InkShelf {
    private struct Key: Hashable, Sendable { let text: String, style: InkWords.Style }

    private static let shelf = Shelf<Key, InkWords>(most: 400)

    static func words(_ text: String, _ style: InkWords.Style) -> InkWords { shelf.value(Key(text: text, style: style)) { InkWords(text, style) } }
}
