import Accelerate

/// Takes out of the sound of the microphone what the loudspeaker plays, because Wisp knows what that is. It learns how the room changes the sound on its way: a
/// Kalman filter over the frequencies, which does not unlearn that while somebody talks at the same time (Enzner and Vary, 2006).
///
/// All sound has 16,000 samples a second and comes in blocks. It changes itself, because it runs for every one of them.
public struct EchoCanceller {
    /// 16 ms.
    public static let block = 256
    /// So many blocks after it was played, nothing of a sound is expected any more: a quarter of a second, for the way through the Mac and the echo of the room.
    private static let parts = 16
    private static let size = 2 * block, bins = block + 1
    /// How much of what was learnt still holds a block later, and how fast it learns what is no echo.
    private static let steady: Float = 0.998, smooth: Float = 0.9
    private static let unknown: Float = 0.1, least: Float = 1e-8

    /// For each part and frequency: what was played, how the room changes it, and how little is known of that.
    private var played = Spectrum(count: parts * bins), room = Spectrum(count: parts * bins)
    private var doubt = [Float](repeating: unknown, count: parts * bins)
    /// How loud everything else is, for each frequency.
    private var rest = [Float](repeating: 0, count: bins)
    private var last = [Float](repeating: 0, count: block)
    /// How loud it was lately with the echo, and without it.
    private var before = (heard: Float(0), left: Float(0))
    /// How many of the parts are not silent, and which one is the newest.
    private var sounding = 0, newest = 0
    private let fourier = Fourier(size: size)

    public init() {}

    /// - Parameters:
    ///   - heard: One block from the microphone.
    ///   - speech: What was played at that time.
    /// - Returns: What is left of it.
    public mutating func cleaned(_ heard: [Float], of speech: [Float]) -> [Float] {
        newest = (newest + Self.parts - 1) % Self.parts
        played.replace(at: newest * Self.bins, with: fourier.spectrum(of: last + speech))
        last = speech
        sounding = speech.contains { $0 != 0 } ? Self.parts + 1 : max(0, sounding - 1)
        guard sounding > 0 else { return heard }
        let echo = fourier.sound(of: echoSpectrum()).suffix(Self.block)
        let left = vDSP.subtract(heard, Array(echo))
        learn(from: left)
        // With headphones there is no echo, and then what it has learnt is only noise.
        (before.heard, before.left) = (Self.smooth * before.heard + vDSP.sumOfSquares(heard), Self.smooth * before.left + vDSP.sumOfSquares(left))
        return before.left < before.heard ? left : heard
    }

    private func echoSpectrum() -> Spectrum {
        (0..<Self.parts).reduce(into: Spectrum(count: Self.bins)) { sum, part in sum.add(room, at: part * Self.bins, times: played, at: place(part)) }
    }

    /// Where the sound of so many blocks ago is.
    private func place(_ part: Int) -> Int { (newest + part) % Self.parts * Self.bins }

    private mutating func learn(from left: [Float]) {
        let error = fourier.spectrum(of: [Float](repeating: 0, count: Self.block) + left), loudness = error.power(at: 0, count: Self.bins)
        for bin in 0..<Self.bins { rest[bin] = Self.smooth * rest[bin] + (1 - Self.smooth) * loudness[bin] }
        let powers = (0..<Self.parts).map { played.power(at: place($0), count: Self.bins) }
        var all = vDSP.multiply(2, rest)
        for part in 0..<Self.parts {
            for bin in 0..<Self.bins { all[bin] += doubt[part * Self.bins + bin] * powers[part][bin] }
        }
        for part in 0..<Self.parts { learn(part, from: error, power: powers[part], all: all) }
    }

    private mutating func learn(_ part: Int, from error: Spectrum, power: [Float], all: [Float]) {
        let start = part * Self.bins, sound = place(part)
        var next = Spectrum(count: Self.bins)
        for bin in 0..<Self.bins {
            let step = doubt[start + bin] / (all[bin] + Self.least), (xr, xi) = (played.real[sound + bin], played.imaginary[sound + bin])
            let (er, ei) = (error.real[bin], error.imaginary[bin])
            next.real[bin] = room.real[start + bin] + step * (xr * er + xi * ei)
            next.imaginary[bin] = room.imaginary[start + bin] + step * (xr * ei - xi * er)
            doubt[start + bin] *= Self.steady * Self.steady * max(0, 1 - 0.5 * step * power[bin])
        }
        // Only the first half of each part is the echo of this block. The other half belongs to the next one.
        let echo = fourier.sound(of: next).prefix(Self.block)
        room.replace(at: start, with: fourier.spectrum(of: echo + [Float](repeating: 0, count: Self.block)))
        let learnt = room.power(at: start, count: Self.bins)
        for bin in 0..<Self.bins { doubt[start + bin] += (1 - Self.steady * Self.steady) * learnt[bin] }
    }
}

/// Complex numbers, one for each frequency.
struct Spectrum {
    var real: [Float], imaginary: [Float]

    init(count: Int) { (real, imaginary) = ([Float](repeating: 0, count: count), [Float](repeating: 0, count: count)) }
    init(real: [Float], imaginary: [Float]) { (self.real, self.imaginary) = (real, imaginary) }

    mutating func replace(at start: Int, with other: Spectrum) {
        for index in other.real.indices { (real[start + index], imaginary[start + index]) = (other.real[index], other.imaginary[index]) }
    }

    /// Adds the product of a stretch of two others.
    mutating func add(_ one: Spectrum, at first: Int, times other: Spectrum, at second: Int) {
        for index in real.indices {
            let (ar, ai, br, bi) = (one.real[first + index], one.imaginary[first + index], other.real[second + index], other.imaginary[second + index])
            real[index] += ar * br - ai * bi
            imaginary[index] += ar * bi + ai * br
        }
    }

    func power(at start: Int, count: Int) -> [Float] {
        (start..<start + count).map { real[$0] * real[$0] + imaginary[$0] * imaginary[$0] }
    }
}

/// From sound to frequencies and back.
final class Fourier {
    private let size: Int
    private let there: vDSP.DiscreteFourierTransform<Float>, back: vDSP.DiscreteFourierTransform<Float>
    private let silence: [Float]

    init(size: Int) {
        // Only a size that is no power of two makes these fail.
        guard let there = try? vDSP.DiscreteFourierTransform(count: size, direction: .forward, transformType: .complexComplex, ofType: Float.self),
              let back = try? vDSP.DiscreteFourierTransform(count: size, direction: .inverse, transformType: .complexComplex, ofType: Float.self)
        else { preconditionFailure("\(size) is a size") }
        (self.size, self.there, self.back, silence) = (size, there, back, [Float](repeating: 0, count: size))
    }

    func spectrum(of sound: some Collection<Float>) -> Spectrum {
        let all = there.transform(real: Array(sound), imaginary: silence)
        return Spectrum(real: Array(all.real[...(size / 2)]), imaginary: Array(all.imaginary[...(size / 2)]))
    }

    /// The upper half of the frequencies mirrors the lower one.
    func sound(of spectrum: Spectrum) -> [Float] {
        let real = spectrum.real + spectrum.real[1..<size / 2].reversed(), imaginary = spectrum.imaginary + spectrum.imaginary[1..<size / 2].reversed().map { -$0 }
        return vDSP.multiply(1 / Float(size), back.transform(real: real, imaginary: imaginary).real)
    }
}
