import CoreAudio

/// Facts about the Mac's microphones. Reading them needs no permission.
enum InputDevice {
    /// The system's current input device.
    static var current: AudioDeviceID? {
        let system = AudioObjectID(kAudioObjectSystemObject)
        let device = first(kAudioHardwarePropertyDefaultInputDevice, of: system, scope: kAudioObjectPropertyScopeGlobal)
        return device == kAudioObjectUnknown ? nil : device
    }

    /// How many frames late the device hands over what it picks up, in its own words. A wireless one says over 100 ms.
    static func latency(of device: AudioDeviceID) -> UInt32 {
        let ofDevice = first(kAudioDevicePropertyLatency, of: device, scope: kAudioObjectPropertyScopeInput)
        let stream = first(kAudioDevicePropertyStreams, of: device, scope: kAudioObjectPropertyScopeInput)
        let ofStream = stream.flatMap { first(kAudioStreamPropertyLatency, of: $0, scope: kAudioObjectPropertyScopeGlobal) }
        return (ofDevice ?? 0) + (ofStream ?? 0)
    }

    /// The first value of a property that is a number, or a list of them.
    private static func first(
        _ selector: AudioObjectPropertySelector, of object: AudioObjectID, scope: AudioObjectPropertyScope
    ) -> UInt32? {
        var address = AudioObjectPropertyAddress(mSelector: selector, mScope: scope, mElement: kAudioObjectPropertyElementMain)
        var value = UInt32(0)
        var size = UInt32(MemoryLayout<UInt32>.size)
        let status = AudioObjectGetPropertyData(object, &address, 0, nil, &size, &value)
        return status == noErr && size > 0 ? value : nil
    }
}
