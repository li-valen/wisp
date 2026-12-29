import Foundation

/// A control by its kind and its name, to find it again in a newer list, wherever it is by then.
///
/// A wrong button is worse than none. So two that fit are as good as none, and a name that fits exactly comes before one that only fits nearly.
public struct NamedControl: Equatable, Sendable {
    /// Nil for any kind.
    public let kind: ElementKind?
    public let name: String

    public init(_ kind: ElementKind?, _ name: String) { (self.kind, self.name) = (kind, name) }

    /// Nil for one without a name: nothing would tell it from others.
    public init?(_ element: ScreenElement) {
        guard !Self.plain(element.name).isEmpty else { return nil }
        self.init(element.kind, element.name)
    }

    /// The only one that is called this. Nil if there is none, or if it could be another one, too.
    ///
    /// It may be dimmed: that is still where it is, and whether it can be pressed is another question (`states`). A list that `isCut` may have left out
    /// a second one with that name.
    public func find(in list: ElementList) -> ScreenElement? {
        let options = list.elements.filter { kind == nil || $0.kind == kind }
        guard !Self.plain(name).isEmpty else { return nil }
        for fits in [isExactly, isPlainly, isButForACount, isCutOff] {
            let hits = options.filter(fits)
            if !hits.isEmpty { return hits.count == 1 ? hits[0] : nil }
        }
        return nil
    }

    private func isExactly(_ element: ScreenElement) -> Bool { element.name == name }
    private func isPlainly(_ element: ScreenElement) -> Bool { Self.plain(element.name) == Self.plain(name) }
    private func isButForACount(_ element: ScreenElement) -> Bool { ControlName.isSame(Self.plain(element.name), Self.plain(name), kind: element.kind) }

    /// Claude gets long names cut off, and says them as it got them.
    private func isCutOff(_ element: ScreenElement) -> Bool {
        name.hasSuffix("…") && name.count >= ListLimits.nameCharacters && Self.plain(element.name).hasPrefix(Self.plain(name))
    }

    /// "Export To…" and "Export to..." are "Export To".
    private static func plain(_ name: String) -> String {
        let words = name.lowercased().split(whereSeparator: \.isWhitespace).joined(separator: " ")
        return String(words.reversed().drop { $0 == "." || $0 == "…" || $0 == " " }.reversed())
    }
}
