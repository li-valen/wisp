import Foundation

/// What a recognizer made of one recording. Times are in seconds from the start of the sound.
struct Heard: Sendable {
    struct Text: Sendable {
        let at: Double
        let text: String
        /// The recognizer took it for all that would come.
        var isSettled = false
    }

    /// Everything it wrote while the sound went on, in order.
    let soFar: [Text]
    let final: String
    /// How long after the last sound the final text stood there.
    let wait: Double
}

/// Something that turns sound into text. `isPaced` hands the sound over as fast as a microphone does, which is the only way to time it.
protocol Hearing: Sendable {
    var name: String { get }
    func hear(_ sound: [Float], isPaced: Bool, expecting words: [String]) async throws -> Heard
}

/// Seconds since it was made.
struct Stopwatch: Sendable {
    private let start = ContinuousClock.now
    var seconds: Double { Self.seconds(start.duration(to: .now)) }
    func wait(until time: Double) async throws { try await Task.sleep(until: start + .seconds(time), clock: .continuous) }
    static func seconds(_ duration: Duration) -> Double { Double(duration.components.seconds) + Double(duration.components.attoseconds) / 1e18 }
}

extension Array where Element == Float {
    /// Pieces as the engine of a Mac hands them over: 100 ms, whatever it is asked for.
    var microphonePieces: [ArraySlice<Float>] {
        let piece = Int(Recording.sampleRate / 10)
        return stride(from: 0, to: count, by: piece).map { self[$0..<Swift.min($0 + piece, count)] }
    }
}
