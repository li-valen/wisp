import XCTest
@testable import WispCore

final class VoiceBandTests: XCTestCase {
    private func tone(_ frequency: Double, rate: Double, seconds: Double = 0.5) -> [Float] { (0 ..< Int(rate * seconds)).map { Float(0.1 * sin(2 * .pi * frequency * Double($0) / rate)) } }

    private func decibels(_ channels: [[Float]], rate: Double) -> Double {
        var band = VoiceBand(sampleRate: rate)
        func hear(_ rest: ArraySlice<[Float]>, _ found: [UnsafeBufferPointer<Float>]) -> Double {
            guard let first = rest.first else { return band.decibels(of: found) }
            return first.withUnsafeBufferPointer { hear(rest.dropFirst(), found + [$0]) }
        }
        _ = hear(channels[...], [])  // it needs a moment to swing in
        return hear(channels[...], [])
    }

    func testAVoiceIsAsLoudAsItIsAndTheMainsAreNot() {
        for rate in [16_000.0, 44_100, 48_000] {
            XCTAssertEqual(decibels([tone(1_000, rate: rate)], rate: rate), -23, accuracy: 0.5, "\(rate)")
            XCTAssertLessThan(decibels([tone(60, rate: rate)], rate: rate), -40, "\(rate)")
        }
    }

    func testTheLoudestChannelCounts() {
        XCTAssertEqual(decibels([tone(1_000, rate: 48_000).map { $0 / 10 }, tone(1_000, rate: 48_000)], rate: 48_000), -23, accuracy: 0.5)
    }

    func testNothingIsVerySoft() {
        XCTAssertLessThan(decibels([[Float](repeating: 0, count: 4_800)], rate: 48_000), -200)
        XCTAssertLessThan(decibels([], rate: 48_000), -200)
    }
}
