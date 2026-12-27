import Combine
import CoreAudio
import Foundation

/// A microphone as the person knows it. How they are listed is adapted from Freefall, see THIRD_PARTY.md.
struct InputMicrophone: Identifiable, Equatable, Sendable {
    /// Lasts, also while it is unplugged and after a restart. The number of a device does not.
    let id: String
    let name: String
    /// Takes about a second before it hears anything.
    var isWireless = false
}

/// Which microphones there are. Reading this needs no permission and opens none.
struct Microphones: Sendable {
    /// The ones that System Settings lists under Sound.
    var all: @Sendable () -> [InputMicrophone]
    /// The one that macOS uses.
    var current: @Sendable () -> AudioDeviceID?
    /// Nil while it is not connected.
    var find: @Sendable (_ id: String) -> AudioDeviceID?
    var id: @Sendable (AudioDeviceID) -> String?
    var isConnected: @Sendable (AudioDeviceID) -> Bool
    /// Calls back on that queue whenever a microphone comes or goes, or macOS takes another one, until the result is let go of.
    var watch: @Sendable (DispatchQueue, @escaping @Sendable () -> Void) -> AnyCancellable

    static let mac = Microphones(
        all: { InputDevice.all.compactMap(InputDevice.microphone) }, current: { InputDevice.current }, find: InputDevice.find,
        id: { InputDevice.text(kAudioDevicePropertyDeviceUID, of: $0) },
        isConnected: { InputDevice.first(kAudioDevicePropertyDeviceIsAlive, of: $0, scope: kAudioObjectPropertyScopeGlobal) == 1 },
        watch: InputDevice.watch
    )
}

/// The microphone of one hold: the chosen one while it is connected, and otherwise the one that macOS uses. The next hold looks again, so
/// one that was plugged in comes back by itself.
struct MicrophonePick: Sendable {
    /// Nil to go by macOS.
    var chosen: String?
    var microphones = Microphones.mac

    struct Pick: Equatable {
        let device: AudioDeviceID
        /// It has to be asked for, because macOS would take another one.
        let isAskedFor: Bool
    }

    /// - Parameter mayChoose: No once the chosen one failed. Then macOS's own is better than none.
    func find(mayChoose: Bool = true) -> Pick? {
        let current = microphones.current()
        if mayChoose, let chosen, let device = microphones.find(chosen) { return Pick(device: device, isAskedFor: device != current) }
        return current.map { Pick(device: $0, isAskedFor: false) }
    }

    /// In the middle of a sentence a chosen microphone is only left when it is gone, and a better one is not taken, because the words that
    /// are said until another one runs are lost.
    func isStillRight(_ device: AudioDeviceID?) -> Bool {
        guard chosen != nil, let device else { return device == microphones.current() }
        return microphones.isConnected(device)
    }
}

// MARK: - The Mac's own

extension InputDevice {
    fileprivate static var all: [AudioDeviceID] {
        var address = address(kAudioHardwarePropertyDevices, kAudioObjectPropertyScopeGlobal)
        var size = UInt32(0)
        guard AudioObjectGetPropertyDataSize(system, &address, 0, nil, &size) == noErr else { return [] }
        var devices = [AudioDeviceID](repeating: kAudioObjectUnknown, count: Int(size) / MemoryLayout<AudioDeviceID>.size)
        guard AudioObjectGetPropertyData(system, &address, 0, nil, &size, &devices) == noErr else { return [] }
        return Array(devices.prefix(Int(size) / MemoryLayout<AudioDeviceID>.size))
    }

    /// Nil for loudspeakers, and for what macOS and apps make for themselves.
    fileprivate static func microphone(_ device: AudioDeviceID) -> InputMicrophone? {
        let input = kAudioObjectPropertyScopeInput
        guard first(kAudioDevicePropertyStreams, of: device, scope: input) != nil,
              first(kAudioDevicePropertyDeviceCanBeDefaultDevice, of: device, scope: input) == 1,
              first(kAudioDevicePropertyIsHidden, of: device, scope: kAudioObjectPropertyScopeGlobal) != 1,
              let id = text(kAudioDevicePropertyDeviceUID, of: device), !id.hasPrefix(madeByMacOS) else { return nil }
        let transport = first(kAudioDevicePropertyTransportType, of: device, scope: kAudioObjectPropertyScopeGlobal)
        let name = text(kAudioObjectPropertyName, of: device) ?? ""
        return InputMicrophone(id: id, name: name.isEmpty ? "Microphone without a name" : name, isWireless: transport.map(wireless.contains) ?? false)
    }

    /// An audio engine puts the microphone and the loudspeaker together in a device of this name, which only its own app sees.
    private static let madeByMacOS = "CADefaultDeviceAggregate"
    private static let wireless = [
        kAudioDeviceTransportTypeBluetooth, kAudioDeviceTransportTypeBluetoothLE, kAudioDeviceTransportTypeContinuityCaptureWireless,
    ]

    @Sendable fileprivate static func find(_ id: String) -> AudioDeviceID? {
        var address = address(kAudioHardwarePropertyTranslateUIDToDevice, kAudioObjectPropertyScopeGlobal)
        var (id, device) = (id as CFString, AudioDeviceID(kAudioObjectUnknown))
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        let status = withUnsafePointer(to: &id) {
            AudioObjectGetPropertyData(system, &address, UInt32(MemoryLayout<CFString>.size), $0, &size, &device)
        }
        return status == noErr && device != kAudioObjectUnknown ? device : nil
    }

    fileprivate static func text(_ selector: AudioObjectPropertySelector, of device: AudioDeviceID) -> String? {
        var address = address(selector, kAudioObjectPropertyScopeGlobal)
        var text: Unmanaged<CFString>?
        var size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        guard AudioObjectGetPropertyData(device, &address, 0, nil, &size, &text) == noErr else { return nil }
        return text?.takeRetainedValue() as String?
    }

    @Sendable fileprivate static func watch(on queue: DispatchQueue, _ onChange: @escaping @Sendable () -> Void) -> AnyCancellable {
        let block: AudioObjectPropertyListenerBlock = { _, _ in onChange() }
        let selectors = [kAudioHardwarePropertyDevices, kAudioHardwarePropertyDefaultInputDevice]
        for selector in selectors {
            var address = address(selector, kAudioObjectPropertyScopeGlobal)
            AudioObjectAddPropertyListenerBlock(system, &address, queue, block)
        }
        return AnyCancellable {
            for selector in selectors {
                var address = address(selector, kAudioObjectPropertyScopeGlobal)
                AudioObjectRemovePropertyListenerBlock(system, &address, queue, block)
            }
        }
    }

    private static let system = AudioObjectID(kAudioObjectSystemObject)

    private static func address(_ selector: AudioObjectPropertySelector, _ scope: AudioObjectPropertyScope) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector, mScope: scope, mElement: kAudioObjectPropertyElementMain)
    }
}
