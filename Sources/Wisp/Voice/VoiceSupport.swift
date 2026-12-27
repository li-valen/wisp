import FluidAudio
import Foundation

/// Which Macs can run the natural voice. A crash inside Core ML takes all of Wisp with it, so a system that is known for it
/// is left out.
enum VoiceSupport {
    /// Nil when it can run here, otherwise the reason to show.
    static func problem(
        on system: OperatingSystemVersion = ProcessInfo.processInfo.operatingSystemVersion, isAppleSilicon: Bool = isAppleSilicon
    ) -> String? {
        guard isAppleSilicon else { return "The natural voice needs a Mac with Apple silicon." }
        guard system.majorVersion >= 15 else { return "The natural voice needs macOS 15 or later." }
        // An error in Apple's BNNS can end the app there. macOS 26.6 fixed it (FluidAudio issues 817 and 844).
        if system.majorVersion == 26, (4...5).contains(system.minorVersion) {
            return "This version of macOS can crash with the natural voice. Update to macOS 26.6 to use it."
        }
        return nil
    }

    static var isAppleSilicon: Bool {
        #if arch(arm64)
        return true
        #else
        return false
        #endif
    }
}

/// Which part of the chip makes the sound. Both use the Neural Engine for most of the work, and each needs files of its own.
enum KokoroRoute: Equatable {
    case graphics
    case neuralEngine

    /// FluidAudio's own choice: Metal can end the app on macOS 27, and the other way can on macOS 26 (seen on 26.6 with sentences
    /// over six seconds).
    static var forThisMac: KokoroRoute { route(on: ProcessInfo.processInfo.operatingSystemVersion) }
    static func route(on system: OperatingSystemVersion) -> KokoroRoute { system.majorVersion >= 27 ? .neuralEngine : .graphics }

    var units: KokoroAneComputeUnits { self == .graphics ? .aneTailGpu : .aneTailCpu }

    func needs(_ file: VoiceFile) -> Bool {
        switch self {
        case .graphics: return !file.path.contains("/KokoroGeneratorFold_")
        case .neuralEngine: return !file.path.contains("/KokoroSourceGenerator.")
        }
    }
}
