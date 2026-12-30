import Foundation
import WispHandsCore

/// Sets a slider or a stepper to a number, in front and behind alike.
struct NumberSetter<Desktop: AccessDesktop>: Sendable {
    private static var settling: Duration { .milliseconds(200) }
    private static var mostSteps: Int { 60 }
    /// Of the number itself: a slider rounds to its marks.
    private static var tolerance: Double { 0.01 }

    let probe: ScreenProbe<Desktop>
    let gate: InputGate

    func set(_ text: String, on node: Desktop.Node, kind: ElementKind) async throws {
        guard let wanted = Self.number(in: text) else { throw HandsFailure.wantsNumber }
        guard let before = try await value(of: node) else { throw NeedsHands() }
        if Self.isSame(before, wanted) { return }
        // A stepper says "ok", shows the number, and its app hears nothing of it.
        if kind == .slider, try await takes(wanted, node) { return }
        try await step(to: wanted, node)
    }

    private func takes(_ wanted: Double, _ node: Desktop.Node) async throws -> Bool {
        try gate.check()
        do { try node.set(number: wanted) } catch let error as AccessError where ![.gone, .notAllowed, .busy].contains(error) { return false }
        gate.notesPress()
        return try await probe.waits(Self.settling) { try await value(of: node).map { Self.isSame($0, wanted) } ?? false }
    }

    /// One step after the other, each only once the one before it can be seen.
    private func step(to wanted: Double, _ node: Desktop.Node) async throws {
        guard var now = try await value(of: node) else { throw HandsFailure.wantsNumber }
        let isUp = wanted > now
        for index in 0..<Self.mostSteps {
            if Self.isSame(now, wanted) { return }
            if isUp ? now > wanted : now < wanted { break }
            guard try node.does(isUp ? .increment : .decrement, through: gate) else {
                if index == 0 { throw NeedsHands() }
                break
            }
            let before = now
            guard try await probe.waits(Self.settling, until: {
                now = try await value(of: node) ?? before
                return now != before
            }) else { break }
        }
        if !Self.isSame(now, wanted) { throw HandsFailure.wantsNumber }
    }

    private func value(of node: Desktop.Node) async throws -> Double? { try await probe.answer(node.details).value.flatMap(Self.number) }

    static func number(in text: String) -> Double? {
        Double(text.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: ",", with: ".").filter { $0 != "%" })
    }

    private static func isSame(_ one: Double, _ other: Double) -> Bool { abs(one - other) <= max(abs(other), 0.01) * tolerance }
}
