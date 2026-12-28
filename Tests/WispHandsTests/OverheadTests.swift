import CoreGraphics
import WispHandsCore
import XCTest
@testable import WispHands

/// What the runner itself costs: everything between Claude's text and the posted event, except the pauses that apps need,
/// the flight, and the apps. The limits are loose, because a busy Mac must not fail them. The numbers are for a release
/// build; HANDS.md, section 9, says how to get them.
@MainActor
final class OverheadTests: XCTestCase {
    private struct NoSettling: ScreenSettling {
        func begin() {}
        func settle(_ moment: SettleMoment) {}
        func end() {}
    }

    private static let steps = 24
    private static let runs = 15

    /// A window with as many controls as a list can hold.
    private func fullMac(area: String = "Body") -> FakeMac {
        let mac = FakeMac(launchTime: .zero)
        let window = mac.addApp("Notes", "com.apple.Notes", window: "Groceries")
        mac.add("AXTextArea", area, at: CGRect(x: 800, y: 40, width: 300, height: 700), in: window)
        for index in 0..<79 {
            let frame = CGRect(x: 20 + Double(index % 5) * 140, y: 40 + Double(index / 5) * 30, width: 120, height: 24)
            mac.add("AXButton", "Button \(index)", at: frame, in: window) { $0.act = { _ in } }
        }
        return mac
    }

    private func milliseconds(_ duration: Duration) -> Double { duration / .milliseconds(1) }

    private func median(_ values: [Double]) -> Double { values.sorted()[values.count / 2] }

    private func report(_ what: String, _ values: [Double], atMost limit: Double, line: UInt = #line) {
        let sorted = values.sorted()
        let numbers = [median(values), sorted[sorted.count * 9 / 10]].map { String(format: "%.3f", $0) }
        print("MEASURED \(what): median \(numbers[0]) ms, 9 of 10 within \(numbers[1]) ms")
        XCTAssertLessThan(median(values), limit, what, line: line)
    }

    /// The time of a whole task, for replies with that many copies of a step.
    private func times(_ step: @escaping @Sendable (String) -> String, copies: Int) async throws -> [Double] {
        var times: [Double] = []
        for _ in 0..<Self.runs {
            let kit = WholeTaskKit(
                fullMac(), settling: NoSettling(), sleep: { _ in },
                model: ScriptedModel(pieceLength: 20) { _, message, write in
                    write(String(repeating: step(message) + "\n", count: copies) + "@do done \"Ready.\"\n")
                }
            )
            let start = ContinuousClock.now
            let outcome = try await kit.run("Do it")
            times.append(milliseconds(start.duration(to: .now)))
            XCTAssertEqual(outcome, .done("Ready."))
        }
        return times
    }

    func testCostOfACommand() async throws {
        let empty = median(try await times({ _ in "" }, copies: 0))
        let steps: [(String, @Sendable (String) -> String)] = [
            ("key", { _ in "@do key down" }),
            ("click on a button of the list", { "@do click \($0.id(of: "button \"Button 40\""))" }),
            ("double click on a button of the list", { "@do double \($0.id(of: "button \"Button 40\""))" }),
            ("type 20 characters into an element", { "@do type \($0.id(of: "area")) \"Milk, eggs and bread\"" }),
        ]
        for (name, step) in steps {
            let costs = try await times(step, copies: Self.steps).map { ($0 - empty) / Double(Self.steps) }
            report("one command, \(name)", costs, atMost: 25)
        }
        print("MEASURED a task without a step, with one look at 80 controls: median \(String(format: "%.3f", empty)) ms")
    }

    /// Every trip to an app takes as long as the app likes, so what a step asks for is counted. That a task knows its own window, and can go on in
    /// it while the person works elsewhere, may cost a step in front two trips. The numbers are what the same steps would have taken before that: on 28
    /// December both versions were counted side by side with a real window, and `FakeMac` counts what the new one asked there. Watched, an area without a
    /// name is looked at once more in a second list.
    func testHowOftenAStepAsksTheAppInFront() async throws {
        func trips(_ step: @escaping @Sendable (String) -> String, copies: Int, isWatched: Bool, area: String) async throws -> Int {
            let mac = fullMac(area: area)
            let kit = WholeTaskKit(mac, settling: NoSettling(), isWatched: isWatched, sleep: { _ in }, model: ScriptedModel(pieceLength: 200) { _, message, write in
                mac.trips = 0
                write(String(repeating: step(message) + "\n", count: copies) + "@do done \"Ready.\"\n")
            })
            let outcome = try await kit.run("Do it")
            XCTAssertEqual(outcome, .done("Ready."))
            return mac.trips
        }
        typealias Step = @Sendable (String) -> String
        let press: Step = { "@do click \($0.id(of: "button \"Button 40\""))" }, key: Step = { _ in "@do key down" }
        let type: Step = { "@do type \($0.id(of: "area")) \"Milk\"" }, pixel: Step = { _ in "@do click 80 52" }
        let steps: [(String, before: Int, isWatched: Bool, area: String, Step)] = [
            ("click on a button", 17, false, "Body", press), ("key", 10, false, "Body", key), ("type into an area", 30, false, "Body", type),
            ("click on a pixel", 12, false, "Body", pixel), ("click on a button", 17, true, "Body", press), ("key", 10, true, "Body", key),
            ("type into an area without a name", 380, true, "", type), ("click on a pixel", 12, true, "Body", pixel),
        ]
        for (name, before, isWatched, area, step) in steps {
            let one = try await trips(step, copies: 1, isWatched: isWatched, area: area), two = try await trips(step, copies: 2, isWatched: isWatched, area: area)
            print("COUNTED \(name)\(isWatched ? ", watched" : ""): \(two - one) trips, and \(2 * one - two) for the first step of a task")
            XCTAssertLessThanOrEqual(two - one, before + 2, "\(name), watched \(isWatched)")
        }
    }

    func testTimeFromTheEndOfALineToTheEvent() async throws {
        var costs: [Double] = []
        for _ in 0..<Self.runs {
            let mac = fullMac()
            let written = CallTimes()
            let kit = WholeTaskKit(mac, settling: NoSettling(), sleep: { _ in }, model: ScriptedModel { _, _, write in
                write("One moment.\n@do key cmd+n")
                try await Task.sleep(for: .milliseconds(5))
                written.note()
                write("\n")
                try await Task.sleep(for: .milliseconds(20))
                write("@do done \"Ready.\"\n")
            })
            let outcome = try await kit.run("Do it")
            XCTAssertEqual(outcome, .done("Ready."))
            let (from, to) = (try XCTUnwrap(written.first), try XCTUnwrap(mac.firstPost))
            costs.append(milliseconds(from.duration(to: to)))
        }
        report("from the end of an @do line to its first event", costs, atMost: 25)
    }

    func testCostOfALook() async throws {
        let mac = fullMac()
        let reader = ElementReader(desktop: mac)
        var (reading, writing): ([Double], [Double]) = ([], [])
        for _ in 0..<Self.runs {
            let start = ContinuousClock.now
            let list = try await reader.read()
            let middle = ContinuousClock.now
            let look = ScreenLook(pictures: NoCamera.pictures, screens: [FakeMac.screen], list: list)
            let message = HandsPrompt.message(for: HandsTurn(number: 1, request: "Do it", look: look))
            reading.append(milliseconds(start.duration(to: middle)))
            writing.append(milliseconds(middle.duration(to: .now)))
            XCTAssertEqual(message.split(separator: "\n").count, 85, "the app, 80 controls, the request and what goes around the list")
        }
        report("listing 80 controls, without the app's own time", reading, atMost: 50)
        report("writing that list for Claude", writing, atMost: 50)
    }

    func testAStopIsImmediate() async throws {
        var costs: [Double] = []
        for _ in 0..<Self.runs {
            let mac = fullMac()
            let text = String(repeating: "All work and no play. ", count: 100)
            let kit = WholeTaskKit(mac, settling: NoSettling(), model: ScriptedModel(pieceLength: 500) { _, message, write in
                write("@do type \(message.id(of: "area")) \"\(text)\"\n")
            })
            let running = Task { try await kit.run("Do it") }
            await kit.waitUntil("some text") { mac.posted.contains { if case .text = $0 { return true } else { return false } } }
            let start = ContinuousClock.now
            kit.loop.stop(.escape)
            costs.append(milliseconds(start.duration(to: .now)))
            let outcome = try await running.value
            XCTAssertEqual(outcome, .stopped(.escape))
        }
        report("until a stop holds", costs, atMost: 25)
    }

    /// With the real pauses, the real settler and a real flight time.
    func testATypicalTaskWithItsPauses() async throws {
        var costs: [Double] = []
        for _ in 0..<5 {
            let kit = WholeTaskKit(fullMac(), model: ScriptedModel(pieceLength: 500) { _, message, write in
                write("@do open \"Notes\"\n@do key cmd+n\n@do type \(message.id(of: "area")) ")
                write("\"Shopping list\\nMilk\\nEggs\"\n@do done \"Ready.\"\n")
            })
            kit.stage.onApproach = { aim in
                if aim.point != nil { do { try await Task.sleep(for: HandsTiming.flight) } catch { return } }
            }
            let start = ContinuousClock.now
            let outcome = try await kit.run("Do it")
            costs.append(milliseconds(start.duration(to: .now)))
            XCTAssertEqual(outcome, .done("Ready."))
        }
        report("open, a shortcut and a list of three lines, with every pause", costs, atMost: 2_000)
    }
}

final class CallTimes: @unchecked Sendable {
    private let lock = NSLock()
    private var time: ContinuousClock.Instant?

    var first: ContinuousClock.Instant? { lock.withLock { time } }
    func note() { lock.withLock { time = time ?? .now } }
}
