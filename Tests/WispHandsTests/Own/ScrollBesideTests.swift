import CoreGraphics
import WispHandsCore
import XCTest
@testable import WispHands

/// "Scroll down" for the article beside the essay, while they write on. The wheel takes nothing from the keyboard.
@MainActor
final class ScrollBesideTests: XCTestCase {
    private let mac = FakeMac(), stage = MacStage()
    private let article = CGPoint(x: 1000, y: 400), paper = CGPoint(x: 300, y: 400)
    private var essay = MacNode(mac: FakeMac(), id: 0)

    override func setUp() async throws {
        let window = mac.addApp("Pages", "com.apple.iWork.Pages", window: "Essay"), source = mac.addApp("Preview", "com.apple.Preview", window: "Source.pdf")
        mac.lock.withLock {
            mac.items[window.id]?.frame = CGRect(x: 0, y: 0, width: 700, height: 900)
            mac.items[source.id]?.frame = CGRect(x: 700, y: 0, width: 700, height: 900)
        }
        essay = mac.add("AXTextArea", "Essay", at: CGRect(x: 0, y: 40, width: 600, height: 800), in: window)
        mac.putFocus(on: essay)
    }

    private var wheel: Int { mac.posted.filter { if case .scroll = $0 { true } else { false } }.count }

    private func scroll(at place: CGPoint, steps: Int = 5, _ happens: @escaping @Sendable (FakeMac) async throws -> Void) async throws -> String {
        let mac = mac, kit = WholeTaskKit(mac, model: ScriptedModel { _, _, _ in }), asked = ContinuousClock.now
        mac.lock.withLock { mac.pointer = place }
        let person = Task { while !Task.isCancelled { try await happens(mac) } }
        defer { person.cancel() }
        try await Task.sleep(for: .milliseconds(300))
        let step = HandStep(.scroll(.down, steps: steps, at: .pixel(PicturePixel(x: place.x, y: place.y))), isSafe: true)
        do { return "\(try await OwnSteps(tools: kit.tools, stage: stage).run(on: [FakeMac.screen], asksBeforeRisky: true, askedAt: asked) { _ in [step] })" } catch {
            return "\(error)"
        }
    }

    private static let writes: @Sendable (FakeMac) async throws -> Void = { mac in
        mac.personTypes("x")
        try await Task.sleep(for: .milliseconds(120))
    }

    func testTheirKeysNeitherHoldItUpNorStopIt() async throws {
        let begin = ContinuousClock.now
        let end = try await scroll(at: article, steps: 40, Self.writes)
        XCTAssertEqual(end, "\(HandsOutcome.done(""))")
        XCTAssertEqual(wheel, 40)
        XCTAssertLessThan(begin.duration(to: .now), .seconds(2))
        XCTAssertGreaterThan(mac.value(essay).count, 3)
    }

    /// There it would move away what they write.
    func testInTheirOwnWindowItWaitsForAPause() async throws {
        let end = try await scroll(at: paper, Self.writes)
        XCTAssertEqual(end, "\(HandsOutcome.gaveUp(.busy))")
        XCTAssertEqual(wheel, 0)
    }

    func testTheMouseHoldsItUpThereToo() async throws {
        let end = try await scroll(at: article) { mac in
            mac.lock.withLock { mac.touches.move = .now }
            try await Task.sleep(for: .milliseconds(40))
        }
        XCTAssertEqual(end, "mouseMoves")
        XCTAssertEqual(wheel, 0)
    }
}
