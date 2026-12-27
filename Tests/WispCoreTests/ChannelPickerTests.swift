import XCTest
@testable import WispCore

final class ChannelPickerTests: XCTestCase {
    func testFindsTheMicrophoneOnTheSecondInput() {
        XCTAssertEqual(ChannelPicker.pick(from: [0, 0.1], current: 0), 1)
        XCTAssertEqual(ChannelPicker.pick(from: [0.002, 0.05, 0, 0], current: 0), 1)
    }

    func testStaysWhereItIsWithoutAClearDifference() {
        XCTAssertEqual(ChannelPicker.pick(from: [0.05, 0.1], current: 0), 0)
        XCTAssertEqual(ChannelPicker.pick(from: [0.1, 0.05], current: 1), 1)
        XCTAssertEqual(ChannelPicker.pick(from: [0.1], current: 0), 0)
    }

    func testNoiseInAPauseDoesNotSwitch() {
        XCTAssertEqual(ChannelPicker.pick(from: [0.0025, 0.0001], current: 1), 1)
        XCTAssertEqual(ChannelPicker.pick(from: [0, 0], current: 1), 1)
    }

    func testChannelThatIsGoneFallsBackToTheFirst() {
        XCTAssertEqual(ChannelPicker.pick(from: [0.1], current: 3), 0)
        XCTAssertEqual(ChannelPicker.pick(from: [], current: 0), 0)
    }
}
