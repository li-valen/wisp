import Foundation

/// Which failures are worth another try before the person has to ask again, and how long to wait first.
public enum RetryPolicy {
    public static let maximumRetries = 2
    /// Someone is waiting for an answer, so a longer wait is reported instead.
    private static let longestWait: TimeInterval = 6
    private static let firstWait: TimeInterval = 0.6

    /// Returns nil when trying again would not help. `retry` counts from 1, and `retryAfter` is the server's own wish.
    /// - Parameter hasStandIn: Whether another model can answer. If Claude is overloaded, one more try is then enough, and no long wait.
    public static func wait(
        beforeRetry retry: Int, after error: ClaudeError, retryAfter: TimeInterval?, hasStandIn: Bool = false
    ) -> TimeInterval? {
        let (most, longest) = hasStandIn && error == .overloaded ? (1, firstWait) : (maximumRetries, longestWait)
        guard retry <= most, isPassing(error) else { return nil }
        let wait = retryAfter ?? backoff(retry)
        return wait >= 0 && wait <= longest ? wait : nil
    }

    /// Doubles with every try.
    public static func backoff(_ retry: Int) -> TimeInterval {
        firstWait * pow(2, Double(retry - 1))
    }

    private static func isPassing(_ error: ClaudeError) -> Bool {
        switch error {
        case .rateLimited, .overloaded: true
        case .http(let status, _): (500...599).contains(status)
        case let .other(error): error.isPassing
        case .missingKey, .badKey, .lowCredit, .refused, .emptyReply, .cutOff, .stream, .plan: false
        }
    }
}
