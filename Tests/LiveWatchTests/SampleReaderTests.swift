import CoreMedia
@testable import LiveWatch
import LiveWatchCore
import LiveWatchFakes
import ScreenCaptureKit
import XCTest

/// Samples as ScreenCaptureKit sends them, made up here: nothing is captured.
final class SampleReaderTests: XCTestCase {
    private func sample(
        _ status: SCFrameStatus?, shown: UInt64? = nil, drawn: [CGRect]? = nil, buffer: CVPixelBuffer? = nil
    ) throws -> CMSampleBuffer {
        try MadeUpBuffer.sample(status, shown: shown, drawn: drawn, of: buffer ?? MadeUpBuffer.planes(width: 32, height: 20))
    }

    private func ticks(ago milliseconds: Int64) -> UInt64 {
        mach_absolute_time() - CMClockConvertHostTimeToSystemUnits(CMTime(value: milliseconds, timescale: 1000))
    }

    func testANewPictureComesWithTheTimeItWasShownAndWhereItWasDrawn() throws {
        for status in [SCFrameStatus.complete, .started] {
            let drawn = [CGRect(x: 4, y: 12.5, width: 5, height: 5), CGRect(x: 0, y: 7.9, width: 32, height: 2)]
            let buffer = try MadeUpBuffer.planes(width: 32, height: 20)
            let sample = try sample(status, shown: ticks(ago: 200), drawn: drawn, buffer: buffer)
            guard case let .picture(read, moment?, row)? = SampleReader().reading(sample).1 else {
                return XCTFail("no picture")
            }
            XCTAssertTrue(read === buffer)
            XCTAssertEqual(row, 7)
            let age = moment.duration(to: .now)
            XCTAssertGreaterThan(age, .milliseconds(199))
            XCTAssertLessThan(age, .milliseconds(400))
        }
    }

    func testAPictureWithoutFurtherWords() throws {
        guard case .picture(_, nil, 0)? = SampleReader().reading(try sample(.complete)).1 else { return XCTFail("no picture") }
        let odd = try sample(.complete, drawn: [CGRect.null, CGRect(x: 0, y: Double.nan, width: 1, height: 1)])
        guard case .picture(_, nil, 0)? = SampleReader().reading(odd).1 else { return XCTFail("no picture") }
    }

    func testAnIdleSampleSaysUntilWhenNothingHasChanged() throws {
        let shown = ticks(ago: 500)
        let (reader, _) = SampleReader().reading(try sample(.complete, shown: shown))
        guard case let .still(moment?)? = reader.reading(try sample(.idle, shown: ticks(ago: 100))).1 else {
            return XCTFail("it has a time")
        }
        XCTAssertLessThan(moment.duration(to: .now), .milliseconds(300))
    }

    func testAnIdleSampleWithTheTimeOfTheLastPictureCountsFromItsArrival() throws {
        let shown = ticks(ago: 500)
        let (reader, _) = SampleReader().reading(try sample(.complete, shown: shown))
        for time in [shown, shown, nil] {
            guard case .still(nil)? = reader.reading(try sample(.idle, shown: time)).1 else {
                return XCTFail("that time is no news")
            }
        }
    }

    func testDarkAndSuspendedSaysNothing() throws {
        for status in [SCFrameStatus.blank, .suspended, .stopped, nil] {
            XCTAssertNil(SampleReader().reading(try sample(status, shown: ticks(ago: 1))).1)
        }
    }

    // MARK: - The listener

    func testAClosedListenerIsSilent() throws {
        let log = CallLog()
        let listener = StreamListener { event in
            switch event {
            case .picture: log.add("picture")
            case .still: log.add("still")
            case let .stopped(error): log.add("\(error)")
            }
        }
        listener.hear(try sample(.complete, shown: ticks(ago: 9)))
        listener.hear(try sample(.blank))
        listener.hear(try sample(.idle, shown: ticks(ago: 3)))
        listener.ended(because: SCStreamError(.userStopped))
        listener.close()
        listener.hear(try sample(.complete))
        listener.ended(because: SCStreamError(.userStopped))
        XCTAssertEqual(log.all, ["picture", "still", "endedByUser"])
    }
}
