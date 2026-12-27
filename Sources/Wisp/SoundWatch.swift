import Combine
import CoreAudio
import Foundation
import os

/// Tells when the Mac's sound system changes.
///
/// It listens with a function and not with a block. Swift makes a new block for each call, so macOS would not find the one to take away,
/// answer that all is well, and go on calling it.
enum SoundWatch {
    /// A microphone comes or goes, or macOS takes another one.
    static let microphones = [kAudioHardwarePropertyDevices, kAudioHardwarePropertyDefaultInputDevice]

    private struct Listener: Sendable {
        let queue: DispatchQueue
        let onChange: @Sendable () -> Void
    }

    private struct Listeners {
        var last = 0
        var byNumber: [Int: Listener] = [:]
    }

    /// macOS gets a number and no object, so a call that is already on its way finds nobody instead of something that is gone.
    private static let listeners = OSAllocatedUnfairLock(initialState: Listeners())
    private static let log = Logger(subsystem: "com.valen.wisp", category: "microphone")

    /// Calls back on that queue until the result is let go of.
    static func start(
        for selectors: [AudioObjectPropertySelector], on queue: DispatchQueue, onChange: @escaping @Sendable () -> Void
    ) -> AnyCancellable {
        let number = listeners.withLock { listeners in
            listeners.last += 1
            listeners.byNumber[listeners.last] = Listener(queue: queue, onChange: onChange)
            return listeners.last
        }
        for selector in selectors {
            var address = address(of: selector)
            check(AudioObjectAddPropertyListener(system, &address, heard, UnsafeMutableRawPointer(bitPattern: number)))
        }
        return AnyCancellable {
            listeners.withLock { $0.byNumber[number] = nil }
            for selector in selectors {
                var address = address(of: selector)
                check(AudioObjectRemovePropertyListener(system, &address, heard, UnsafeMutableRawPointer(bitPattern: number)))
            }
        }
    }

    /// Runs on a thread of macOS.
    private static let heard: AudioObjectPropertyListenerProc = { _, _, _, context in
        let number = Int(bitPattern: context)
        // Looked up again on the queue, where somebody may have let go meanwhile.
        listener(number)?.queue.async { listener(number)?.onChange() }
        return noErr
    }

    private static func listener(_ number: Int) -> Listener? { listeners.withLock { $0.byNumber[number] } }

    private static func check(_ status: OSStatus) {
        if status != noErr { log.error("macOS did not take a listener for the microphones: \(status)") }
    }

    private static let system = AudioObjectID(kAudioObjectSystemObject)

    private static func address(of selector: AudioObjectPropertySelector) -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector: selector, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
    }
}
