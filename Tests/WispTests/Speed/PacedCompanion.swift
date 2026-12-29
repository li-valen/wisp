import CoreGraphics
import Foundation
import WispCanvas
import WispCore
@testable import Wisp

/// A companion without a window that takes as long for its way as the real one. Asked for its place, it has flown on since the last time.
@MainActor
final class PacedCompanion: Companion {
    private static let frame = 1.0 / 60
    private let home: CGPoint
    private var last = Date.now
    private(set) var motion: CompanionMotion

    init(beside pointer: CGPoint, on screen: CGRect) {
        home = CompanionMotion.home(beside: pointer, in: screen)
        motion = .resting(at: home)
    }

    private func catchUp() {
        var left = Date.now.timeIntervalSince(last)
        last = .now
        while left > 0 {
            motion = motion.advanced(by: min(left, Self.frame), home: home, isMotionReduced: false)
            left -= Self.frame
        }
    }

    func show() {}
    func hide() {}
    func visit(_ target: CGPoint, label: String) {}
    func hurry(within limit: Double) {}
    func returnHome() {
        catchUp()
        motion = motion.headingHome()
    }

    func fly(to target: CGPoint, label: String, tint: MarkTint, within limit: Double) -> Double {
        catchUp()
        let perch = Perch(target: target, label: label, screen: CGRect(origin: target, size: .zero).insetBy(dx: -1000, dy: -1000))
        let next = motion.departing(toPoint: perch, within: limit)
        motion = next.motion
        return next.wait
    }

    func setOut(for job: PenJob) { setOut(to: Perch(awaiting: job), within: job.limit) }
    func setOut(to target: CGPoint, within limit: Double) {
        setOut(to: Perch(awaiting: target, on: CGRect(origin: target, size: .zero).insetBy(dx: -1000, dy: -1000)), within: limit)
    }

    private func setOut(to perch: Perch, within limit: Double) {
        catchUp()
        motion = motion.settingOut(for: perch, within: limit, isMotionReduced: false)
    }

    func draw(_ job: PenJob) -> Double {
        catchUp()
        let next = motion.departing(toDraw: job, isMotionReduced: false)
        motion = next.motion
        return next.wait
    }
}
