import Foundation

// What the user reads when `HandsLoop.run` throws. Claude gets `HandsFailure.note` instead.

extension AccessError: LocalizedError {
    public var errorDescription: String? {
        switch self {
        case .notAllowed: return "Wisp needs Accessibility permission before it can use your Mac. Allow it in the Wisp panel."
        case .busy: return "The app in front is not answering."
        case .gone, .unsupported: return "The app in front did not let Wisp do that."
        case let .other(code): return "macOS did not let Wisp do that (accessibility error \(code))."
        }
    }
}

/// `HandsBrain` throws this at the end of a reply that got as long as it may be. All that came counts, but its last line may be half of
/// one.
public struct ReplyCutOff: Error {
    public init() {}
}

extension HandsFailure: LocalizedError {
    public var errorDescription: String? { "Wisp could not do that: \(note)." }
}
