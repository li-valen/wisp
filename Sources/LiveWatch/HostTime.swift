import CoreMedia

/// Turns the `displayTime` of a ScreenCaptureKit frame into the time used everywhere else.
///
/// The two do not count from the same start: `displayTime` stands still while the Mac sleeps and `ContinuousClock` does not.
/// Only how long ago it was can be carried over.
public enum HostTime {
    public static func instant(ofTicks ticks: UInt64) -> ContinuousClock.Instant {
        instant(ofTicks: ticks, nowTicks: mach_absolute_time(), now: .now)
    }

    /// Never later than `now`: a frame can carry the time at which it is about to be shown.
    static func instant(ofTicks ticks: UInt64, nowTicks: UInt64, now: ContinuousClock.Instant) -> ContinuousClock.Instant {
        guard ticks < nowTicks else { return now }
        let age = CMClockMakeHostTimeFromSystemUnits(nowTicks - ticks)
        let nanoseconds = CMTimeConvertScale(age, timescale: 1_000_000_000, method: .default).value
        return now - .nanoseconds(nanoseconds)
    }
}
