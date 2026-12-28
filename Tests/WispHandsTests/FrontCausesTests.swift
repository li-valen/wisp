import CoreGraphics
import WispHandsCore
import XCTest
@testable import WispHands

/// Whether an app that has come to the front was brought there by Wisp. No whenever nobody can tell.
final class FrontCausesTests: XCTestCase {
    private let begin = ContinuousClock.now
    private let click = HandCommand.click(.pixel(PicturePixel(x: 1, y: 1)))
    private let figma = RunningApp(name: "Figma", bundleID: "com.figma.Desktop")
    private let long: Duration = .seconds(1_000)

    private func at(_ milliseconds: Int) -> ContinuousClock.Instant { begin + .milliseconds(milliseconds) }

    /// One step, from 0 to 100 ms.
    private func step(_ command: HandCommand, isLink: Bool = false) -> FrontCauses { FrontCauses().beginning(command, isLink: isLink, at: at(0)).ending(at: at(100)) }

    func testWhatComesSoonAfterAStepThatCanOpenSomething() {
        for (command, isCause) in [(click, true), (.key(KeyChord(.named(.enter))), true), (.type(text: "Milk\n", into: nil), true), (.type(text: "Milk", into: nil), false), (.scroll(.down, steps: 5), false)] {
            XCTAssertEqual(step(command).include(7, figma, at: at(1_500), sinceSwitch: long), isCause, "\(command)")
        }
        XCTAssertFalse(step(click).include(7, figma, at: at(2_200), sinceSwitch: long), "That is no moment any more")
        XCTAssertFalse(FrontCauses().include(7, figma, at: at(0), sinceSwitch: long))
        XCTAssertFalse(step(click).include(7, nil, at: at(500), sinceSwitch: long), "Nobody knows what it is")
        XCTAssertTrue(FrontCauses().beginning(click, isLink: false, at: at(0)).include(7, figma, at: at(9_000), sinceSwitch: long), "It is still under way")
    }

    func testAnAppThatWasStartedCountsFromThere() {
        let started = { (time: Int) in RunningApp(name: "Figma", bundleID: "com.figma.Desktop", launched: self.at(time)) }
        XCTAssertTrue(step(click).include(7, started(300), at: at(20_000), sinceSwitch: long))
        XCTAssertFalse(step(click).include(7, started(-200), at: at(500), sinceSwitch: long), "It was starting before")
        XCTAssertFalse(step(click).include(7, started(5_000), at: at(6_000), sinceSwitch: long))
        XCTAssertTrue(step(click).include(7, started(-3_600_000), at: at(500), sinceSwitch: long), "It has been there for an hour")
    }

    func testWhatTheyMayHaveDoneThemselves() {
        XCTAssertFalse(step(click).include(7, figma, at: at(1_000), sinceSwitch: .milliseconds(900)), "They clicked right after the step")
        XCTAssertFalse(step(click).include(7, figma, at: at(1_000), sinceSwitch: .milliseconds(1_300)), "or right before it")
        XCTAssertTrue(step(click).include(7, figma, at: at(1_000), sinceSwitch: .milliseconds(1_700)))
    }

    func testCallsRemindersAndBrowsers() {
        let call = RunningApp(name: "FaceTime", bundleID: "com.apple.FaceTime"), page = RunningApp(name: "Google Chrome", bundleID: "com.google.Chrome")
        let reminder = RunningApp(name: "Reminders", bundleID: "com.apple.reminders")
        for isLink in [false, true] {
            XCTAssertFalse(step(click, isLink: isLink).include(7, call, at: at(500), sinceSwitch: long))
            for app in [page, reminder] { XCTAssertEqual(step(click, isLink: isLink).include(7, app, at: at(500), sinceSwitch: long), isLink, "Only a link opens one for certain") }
        }
        for app in [call, page, reminder] { XCTAssertTrue(FrontCauses().working(in: 7).include(7, app, at: at(60_000), sinceSwitch: long), "The task works there") }
    }

    /// "Open Notes", while the task works in Notes behind their window.
    func testWhatTheyHaveAskedForIsWelcome() {
        let causes = FrontCauses().working(in: 7).welcoming(until: at(8_000))
        XCTAssertFalse(causes.include(7, figma, at: at(3_000), sinceSwitch: long))
        XCTAssertTrue(causes.include(7, figma, at: at(9_000), sinceSwitch: long))
    }

    func testWhichAppsMayCall() {
        for (name, id, kind) in [
            ("FaceTime", "com.apple.FaceTime", ComingApps.Kind.call), ("Telefon", "com.apple.mobilephone", .call), ("Discord Canary", "com.hnc.DiscordCanary", .call),
            ("Zoom Workplace", "", .call), ("Erinnerungen", "com.apple.reminders", .reminder), ("Safari", "com.apple.Safari", .page),
            ("Meet", "com.google.Chrome.app.kjgfgldnnfoeklkmfkjfagphfepbbdan", .page),
        ] { XCTAssertEqual(ComingApps.kind(of: name, id), kind, name) }
        for (name, id) in [("Notes", "com.apple.Notes"), ("", "")] { XCTAssertNil(ComingApps.kind(of: name, id), name) }
    }
}
