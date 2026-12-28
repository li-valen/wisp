import CoreGraphics
import simd
import WispCanvas
import WispVisuals

/// A name in space. It keeps its side of what it names while that moves.
struct SpaceLabel: Sendable {
    enum Host: Equatable, Sendable {
        /// The end of an axis.
        case axis(Place3)
        /// A place before the matrix, or in a picture without one.
        case start(Place3)
        /// A place that the matrix takes along.
        case moving(Place3)
        /// A place on what is only there at the end.
        case end(Place3)
    }

    enum Tone: Equatable, Sendable { case soft, ink, line, marker(Int) }

    let words: InkWords
    let host: Host
    /// From the place to the middle of the words, in points.
    let way: CGVector
    let tone: Tone

    private struct Wish {
        let words: InkWords
        let host: Host
        /// Where it is at the end.
        let place: Place3
        let tone: Tone
    }

    private static let gap: CGFloat = 7

    /// One after the other, each clear of the lines and of the names before it.
    static func plan(
        _ word: SpaceWord, tips: [Place3], ends: [Place3], image: SpaceDrawing.Flat?, kernel: SpaceDrawing.Flat?, axes: Place3, unit: Double, camera: SpaceCamera
    ) -> [SpaceLabel] {
        let columns = word.map?.columns.map { $0 / max(1, unit) * unit } ?? []
        let lines = tips + ends + columns + [Place3(axes.x, 0, 0), Place3(0, axes.y, 0), Place3(0, 0, axes.z)]
        let ink = lines.flatMap { end in (1 ... 24).map { camera.point(end * Double($0) / 24) } }
        let wishes = names(word, tips, ends, unit) + flats(image, "image", kernel, "kernel") + axisNames(axes, unit)
        return wishes.reduce(into: (labels: [SpaceLabel](), frames: [CGRect]())) { result, wish in
            let spot = camera.point(wish.place)
            let away = CGVector(dx: spot.x - camera.origin.x, dy: spot.y - camera.origin.y)
            let options = sides(wish.words.size, away).enumerated().map { rank, way -> (CGVector, CGRect, CGFloat) in
                let size = wish.words.size
                let frame = CGRect(x: spot.x + way.dx - size.width / 2, y: spot.y + way.dy - size.height / 2, width: size.width, height: size.height)
                let covered = result.frames.map { $0.insetBy(dx: -4, dy: -1).intersection(frame) }.reduce(0) { $0 + ($1.isNull ? 0 : $1.width * $1.height) }
                let crossed = ink.filter { frame.insetBy(dx: -2, dy: 1).contains($0) }.count
                return (way, frame, covered + CGFloat(crossed) * 6 + CGFloat(rank))
            }
            guard let best = options.min(by: { $0.2 < $1.2 }) else { return }
            result.labels.append(SpaceLabel(words: wish.words, host: wish.host, way: best.0, tone: wish.tone))
            result.frames.append(best.1)
        }.labels
    }

    /// Around a place, first further out on its own line.
    private static func sides(_ size: CGSize, _ away: CGVector) -> [CGVector] {
        let start = away.dx == 0 && away.dy == 0 ? -CGFloat.pi / 2 : atan2(away.dy, away.dx)
        return [0, 1, -1, 2, -2, 3, -3, 4, 5, -5, 6, -6].map { turn -> CGVector in
            let angle = start + CGFloat(turn) * .pi / 6
            let (x, y) = (cos(angle), sin(angle))
            // As far as it takes for the box of the words to leave the place alone.
            let far = min(abs(x) > 0.01 ? (size.width / 2 + gap) / abs(x) : .infinity, abs(y) > 0.01 ? (size.height / 2 + gap * 0.7) / abs(y) : .infinity)
            return CGVector(dx: x * far, dy: y * far)
        }
    }

    private static func names(_ word: SpaceWord, _ tips: [Place3], _ ends: [Place3], _ unit: Double) -> [Wish] {
        let named = word.vectors.enumerated().filter { !$0.element.name.isEmpty }
        let starts = named.map { index, vector -> Wish in
            Wish(words: InkShelf.words(math(vector.name), .strong), host: .start(tips[index]), place: tips[index], tone: word.map == nil ? .marker(index) : .soft)
        }
        guard word.map != nil else { return starts }
        return word.vectors.indices.filter { simd_length(ends[$0]) > 1e-9 }.map { index in
            Wish(words: InkShelf.words(numbers(ends[index] * unit), .label), host: .moving(tips[index]), place: ends[index], tone: .ink)
        } + starts
    }

    private static func flats(_ image: SpaceDrawing.Flat?, _ imageName: String, _ kernel: SpaceDrawing.Flat?, _ kernelName: String) -> [Wish] {
        func place(_ flat: SpaceDrawing.Flat) -> Place3 {
            switch flat {
            case let .line(end): return end.z < 0 ? -end : end
            case let .patch(patch): return patch.corners.max { $0.y < $1.y } ?? .zero
            }
        }
        return [image.map { Wish(words: InkShelf.words(imageName, .label), host: .end(place($0)), place: place($0), tone: .line) },
                kernel.map { Wish(words: InkShelf.words(kernelName, .label), host: .start(place($0)), place: place($0), tone: .line) }].compactMap { $0 }
    }

    private static func axisNames(_ axes: Place3, _ unit: Double) -> [Wish] {
        let ends = [("x", Place3(axes.x, 0, 0)), ("y", Place3(0, axes.y, 0)), ("z", Place3(0, 0, axes.z))]
        return ends.map { Wish(words: InkShelf.words("$\($0.0)$", .label), host: .axis($0.1), place: $0.1, tone: .soft) }
    }

    /// `u`, `b1` and `v2` as in a book.
    private static func math(_ name: String) -> String {
        let letters = name.prefix { $0.isLetter }, digits = name.dropFirst(letters.count)
        guard letters.count == 1 else { return name }
        return digits.isEmpty ? "$\(letters)$" : "$\(letters)_{\(digits)}$"
    }

    private static func numbers(_ place: Place3) -> String {
        "(" + [place.x, place.y, place.z].map { StageNumber.text(($0 * 100).rounded() / 100, decimals: decimals($0)) }.joined(separator: ", ") + ")"
    }

    /// No more than two, and none that say nothing.
    private static func decimals(_ value: Double) -> Int {
        let hundredths = Int((abs(value) * 100).rounded())
        return hundredths.isMultiple(of: 100) ? 0 : hundredths.isMultiple(of: 10) ? 1 : 2
    }
}
