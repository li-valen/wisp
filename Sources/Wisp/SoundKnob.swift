import AudioToolbox
import CoreAudio
import WispHandsCore

/// The volume and the mute switch of whatever the sound comes out of, to look at and to turn. By CoreAudio, because the volume keys are no keys that an app
/// can press.
struct SoundKnob: Sendable {
    let level: @Sendable () -> SoundLevel
    /// False if the device did not take it.
    let turn: @Sendable (SoundLevel) -> Bool

    /// For tests, so that none ever changes the sound of the Mac that it runs on.
    static let none = SoundKnob(level: { SoundLevel(volume: nil, isMuted: nil) }, turn: { _ in false })
    static let mac = SoundKnob(level: { SoundOutput.level() }, turn: { SoundOutput.turn(to: $0) })
}

extension SoundOutput {
    private static let volume = kAudioHardwareServiceDeviceProperty_VirtualMainVolume

    /// Nil for what cannot be changed: a display often shows a volume and keeps it.
    static func level() -> SoundLevel {
        guard let device = device() else { return SoundLevel(volume: nil, isMuted: nil) }
        let loudness = canChange(volume, of: device) ? read(volume, kAudioObjectPropertyScopeOutput, of: device, Float32(0)) : nil
        let mute = canChange(kAudioDevicePropertyMute, of: device) ? read(kAudioDevicePropertyMute, kAudioObjectPropertyScopeOutput, of: device, UInt32(0)) : nil
        return SoundLevel(volume: loudness.map(Double.init), isMuted: mute.map { $0 != 0 })
    }

    /// Quieter first and louder last, so that nothing is loud for a moment that should not be.
    static func turn(to level: SoundLevel) -> Bool {
        guard let device = device() else { return false }
        let mute = { level.isMuted.map { write(kAudioDevicePropertyMute, of: device, UInt32($0 ? 1 : 0)) } ?? true }
        let loudness = { level.volume.map { write(volume, of: device, Float32($0)) } ?? true }
        return level.isMuted == true ? mute() && loudness() : loudness() && mute()
    }

    private static func device() -> AudioObjectID? {
        read(kAudioHardwarePropertyDefaultOutputDevice, kAudioObjectPropertyScopeGlobal, of: AudioObjectID(kAudioObjectSystemObject), AudioObjectID(0))
    }

    private static func address(_ property: AudioObjectPropertySelector) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: property, mScope: kAudioObjectPropertyScopeOutput, mElement: kAudioObjectPropertyElementMain)
    }

    private static func canChange(_ property: AudioObjectPropertySelector, of device: AudioObjectID) -> Bool {
        var (address, canChange) = (address(property), DarwinBoolean(false))
        return AudioObjectHasProperty(device, &address) && AudioObjectIsPropertySettable(device, &address, &canChange) == noErr && canChange.boolValue
    }

    private static func write<Value>(_ property: AudioObjectPropertySelector, of device: AudioObjectID, _ value: Value) -> Bool {
        var address = address(property)
        return withUnsafeBytes(of: value) { bytes in bytes.baseAddress.map { AudioObjectSetPropertyData(device, &address, 0, nil, UInt32(bytes.count), $0) == noErr } ?? false }
    }
}
