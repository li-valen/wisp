import Carbon.HIToolbox
import WispHandsCore

/// Input methods, such as those for Chinese and Japanese, take typed letters for their own input and would turn "Milk"
/// into something else. So a plain layout is on while Wisp types.
enum InputMethod {
    typealias Resume = @Sendable () async throws -> Void

    /// How long apps get to notice the change.
    static let switchTime: Duration = .milliseconds(50)

    private struct Source: @unchecked Sendable {  // an immutable reference, used on the main thread only
        let source: TISInputSource
    }

    /// Returns what turns the input method on again, or nil when none is on.
    @MainActor
    static func pause() throws -> Resume? {
        guard let current = TISCopyCurrentKeyboardInputSource()?.takeRetainedValue(), !isPlainLayout(current),
              let plain = TISCopyCurrentASCIICapableKeyboardLayoutInputSource()?.takeRetainedValue() else { return nil }
        guard TISSelectInputSource(plain) == noErr else {
            throw HandsFailure.system("the input method could not be turned off, nothing typed")
        }
        let before = Source(source: current)
        return { try await MainActor.run { try resume(before) } }
    }

    @MainActor
    private static func resume(_ before: Source) throws {
        // If the user has picked another one in the meantime, that stays.
        guard let now = TISCopyCurrentKeyboardInputSource()?.takeRetainedValue(), isPlainLayout(now) else { return }
        guard TISSelectInputSource(before.source) == noErr else {
            throw HandsFailure.system("the input method could not be turned on again")
        }
    }

    @MainActor
    static func isPlainLayout(_ source: TISInputSource) -> Bool {
        guard let type = TISGetInputSourceProperty(source, kTISPropertyInputSourceType) else { return false }
        return CFEqual(Unmanaged<CFString>.fromOpaque(type).takeUnretainedValue(), kTISTypeKeyboardLayout)
    }
}
