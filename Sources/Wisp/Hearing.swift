import AudioToolbox
import CoreAudio

/// Whether anybody could hear Wisp now, and wants to. Only looks at the sound of the Mac and never changes it.
@MainActor
final class Hearing {
    /// The switch "Speak answers". It wins: with it off, the sound does not matter.
    var isVoiceWanted: () -> Bool = { true }

    private let look: @Sendable () -> Bool
    private var isSilentAhead: Bool?
    private var looking: Task<Void, Never>?

    init(isSilent: @escaping @Sendable () -> Bool) { look = isSilent }

    var isPossible: Bool { isVoiceWanted() && !isSilent }
    /// What the last look ahead found, or else a look now.
    var isSilent: Bool { isSilentAhead ?? look() }

    /// The first look of all loads the sound system, which takes some 50 ms, and every other 0.3 ms. So it is done in the background, before
    /// there is anything to say.
    /// - Parameter isNew: What was found before does not count any more, not even until this is done.
    func lookAhead(isNew: Bool) {
        if isNew { isSilentAhead = nil }
        looking?.cancel()
        looking = Task {
            let isSilent = await Self.inBackground(look)
            if !Task.isCancelled { isSilentAhead = isSilent }
        }
    }

    func isStillPossible() async -> Bool { isVoiceWanted() ? await isSoundOn() : false }
    func isSoundOn() async -> Bool { await !Self.inBackground(look) }

    private static func inBackground(_ look: @escaping @Sendable () -> Bool) async -> Bool {
        await Task.detached(priority: .userInitiated) { look() }.value
    }
}

/// The volume and the mute switch of whatever the sound comes out of.
enum SoundOutput {
    static func isSilent() -> Bool {
        let system = AudioObjectID(kAudioObjectSystemObject)
        guard let device = read(kAudioHardwarePropertyDefaultOutputDevice, kAudioObjectPropertyScopeGlobal, of: system, AudioObjectID(0)) else {
            return false
        }
        let mute = read(kAudioDevicePropertyMute, kAudioObjectPropertyScopeOutput, of: device, UInt32(0))
        let volume = read(kAudioHardwareServiceDeviceProperty_VirtualMainVolume, kAudioObjectPropertyScopeOutput, of: device, Float32(0))
        return isSilent(isMuted: mute.map { $0 != 0 }, volume: volume)
    }

    /// Nil for what the device does not have. A display can have no volume of its own, and then nobody knows, so Wisp talks.
    static func isSilent(isMuted: Bool?, volume: Float?) -> Bool { isMuted == true || volume.map { $0 <= 0 } == true }

    private static func read<Value>(
        _ property: AudioObjectPropertySelector, _ scope: AudioObjectPropertyScope, of object: AudioObjectID, _ empty: Value
    ) -> Value? {
        var address = AudioObjectPropertyAddress(mSelector: property, mScope: scope, mElement: kAudioObjectPropertyElementMain)
        guard AudioObjectHasProperty(object, &address) else { return nil }
        var (value, size) = (empty, UInt32(MemoryLayout<Value>.size))
        let status = withUnsafeMutablePointer(to: &value) { AudioObjectGetPropertyData(object, &address, 0, nil, &size, $0) }
        return status == noErr ? value : nil
    }
}
