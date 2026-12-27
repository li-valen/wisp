/// Finds a thing from an earlier picture of a display in a newer one, or says that it cannot tell. Plain logic.
///
/// What a thing looks like is not enough: a page has many "Reply" buttons, and the one that is there now need not be the one
/// that was meant. So what is around it has to have moved along, and clearly better than around any other place that looks the
/// same, now or then.
public enum PatchFinder {
    /// Where `thing`, in pixels of `old`, is in `new`. Something that looks as before at its old place has not moved. Lost
    /// when the sizes differ.
    public static func find(_ thing: PixelRect, of old: GrayImage, in new: GrayImage) -> TrackedPlace {
        guard old.bounds == new.bounds else { return .lost }
        return PatchSearch(for: thing, of: old)?.place(in: new) ?? .lost
    }
}

/// The search for one thing, ready to be repeated in one picture after the other.
struct PatchSearch: Sendable {
    /// How much of what was around the thing has to be around a place too, from 0 to 1. Measured with lists of real letters:
    /// around the thing itself nearly every cell is alike, around another one that looks the same rarely more than nine in ten.
    private static let enough = 0.98
    /// By how much it has to be better than every other place.
    private static let clearlyBetter = 0.05
    /// Matches this close together are one place.
    private static let samePlace = 2
    /// How many cells may be compared in one go, about 2 ms. What needs more is large and repeats often, and would hardly be
    /// told apart in any case.
    private static let mostComparisons = 20_000

    private let look: PatchLook
    private let old: GrayImage
    private let corner: PatchMove

    /// `corner` is where the top left pixel of `old` belongs in the new pictures, for a picture that shows only a part. Nil
    /// if there is nothing of the thing in the picture, or no more than its edge.
    init?(for thing: PixelRect, of old: GrayImage, at corner: PatchMove = .still) {
        guard let look = PatchLook(of: thing, in: old, at: corner) else { return nil }
        self.look = look
        self.old = old
        self.corner = corner
    }

    /// The most that any other place in the old picture that looked like the thing had in common with it. To follow a thing
    /// through many pictures, ask once and hand it to `place`.
    func strongestTwin() -> Double {
        guard let whole = SoftPatch(old, part: old.bounds, at: corner),
              let places = places(in: whole, except: .still) else { return 1 }
        if look.isAlone { return places.isEmpty ? 0 : 1 }
        return places.map { support(at: $0, in: whole, fixed: []) }.max() ?? 0
    }

    func place(in new: GrayImage) -> TrackedPlace {
        place(in: new, twin: strongestTwin)
    }

    func place(in new: GrayImage, twin: () -> Double) -> TrackedPlace {
        let here = SoftPatch(new, part: look.window).flatMap { nearby in
            look.match(at: .still, in: nearby, by: look.own).map { support(at: $0, in: nearby, fixed: []) }
        }
        if let here, look.isAlone || here >= Self.enough { return .found(right: 0, down: 0) }
        if let move = moved(in: new, twin: twin) { return .found(right: move.right, down: move.down) }
        return here == nil ? .lost : .found(right: 0, down: 0)
    }

    /// Where it is now, if only one place comes into question.
    private func moved(in new: GrayImage, twin: () -> Double) -> PatchMove? {
        guard let whole = SoftPatch(new, part: new.bounds), let places = places(in: whole), !places.isEmpty else { return nil }
        if look.isAlone { return look.isDistinct && places.count == 1 && twin() == 0 ? places[0].move : nil }
        let fixed = look.fixedCells(in: whole)
        let ranked = places
            .map { (move: $0.move, support: support(at: $0, in: whole, fixed: $0.move == .still ? [] : fixed)) }
            .sorted { $0.support > $1.support }
        let (best, next) = (ranked[0], ranked.dropFirst().first?.support ?? 0)
        guard best.support >= Self.enough, best.support - next >= Self.clearlyBetter,
              best.support - twin() >= Self.clearlyBetter else { return nil }
        return best.move
    }

    /// Every place that looks like the thing, or nil if there are too many to compare.
    private func places(in picture: SoftPatch, except known: PatchMove? = nil) -> [PatchMatch]? {
        guard let moves = PatchProbes(for: look, in: picture).moves(in: picture),
              moves.count * look.sample.count <= Self.mostComparisons else { return nil }
        let matches = moves
            .filter { move in known.map { !move.isClose(to: $0, within: Self.samePlace) } ?? true }
            .compactMap { look.match(at: $0, in: picture, by: look.sample) }
            .sorted { $0.difference < $1.difference }
        var places: [PatchMatch] = []
        for match in matches where !places.contains(where: { $0.move.isClose(to: match.move, within: Self.samePlace) }) {
            places.append(match)
        }
        guard places.count * (look.own.count + look.around.count) <= Self.mostComparisons else { return nil }
        return look.own.count == look.sample.count
            ? places : places.compactMap { look.match(at: $0.move, in: picture, by: look.own) }
    }

    /// `fixed` are the cells that say nothing about a thing that has moved. If nothing else is left, it went alone, like the
    /// buttons that show up on whichever row the mouse is over, and they belong to another row now. Zero as soon as it is too
    /// little to matter, for this place or for another one.
    private func support(at match: PatchMatch, in picture: SoftPatch, fixed: Set<Int>) -> Double {
        let mostDifferent = Double(look.around.count) * (1 - Self.enough + Self.clearlyBetter)
        var (alike, different) = (0, 0)
        for (index, cell) in look.around.enumerated() where !fixed.contains(index) {
            guard let isAlike = look.isAlike(cell, at: match, in: picture) else { continue }
            if isAlike { alike += 1 } else { different += 1 }
            guard Double(different) <= mostDifferent else { return 0 }
        }
        return alike < PatchLook.fewCells ? 0 : Double(alike) / Double(alike + different)
    }
}
