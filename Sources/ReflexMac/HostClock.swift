import Darwin
import ReflexCore

/// The Mac's own clock, in seconds. ScreenCaptureKit counts by the same one.
public struct HostClock: ReflexClock {
    private static let secondsPerTick: Double = {
        var base = mach_timebase_info_data_t()
        mach_timebase_info(&base)
        return Double(base.numer) / Double(max(base.denom, 1)) / 1e9
    }()

    public init() {}

    public static func seconds(ofTicks ticks: UInt64) -> Double { Double(ticks) * secondsPerTick }

    public func now() -> Double { Self.seconds(ofTicks: mach_absolute_time()) }

    /// To some ten microseconds. `usleep` takes a millisecond longer, which adds up over eight hundred clicks.
    public func sleep(until moment: Double) {
        guard moment.isFinite, moment > now() else { return }
        mach_wait_until(UInt64(moment / Self.secondsPerTick))
    }
}
