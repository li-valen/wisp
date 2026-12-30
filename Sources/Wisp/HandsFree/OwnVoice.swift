import AVFoundation
import WispCore
import os

/// Keeps Wisp from hearing itself while the microphone is open: takes its own voice out of the sound, and tells when somebody talks over it. Only for the natural
/// voice, because of the macOS voice nobody gets to know what it plays.
final class OwnVoice: @unchecked Sendable {
    private struct State {
        var filter: OwnVoiceFilter
        /// It talks, and whoever talks as well is told.
        var isTalking = false, isAloud = true
    }

    private let state: OSAllocatedUnfairLock<State>
    /// With the moment in which they have begun. Once, until `talks()` is called again.
    @MainActor var onOver: ((ContinuousClock.Instant) -> Void)?

    init(_ played: PlayedSound) { state = OSAllocatedUnfairLock(uncheckedState: State(filter: OwnVoiceFilter(played))) }

    /// Wisp talks from now on.
    /// - Parameter isAloud: With the Mac muted it writes, and then nothing of it can be heard.
    func talks(isAloud: Bool) {
        state.withLockUnchecked {
            $0.isAloud = isAloud
            guard !$0.isTalking else { return }
            $0.isTalking = true
            $0.filter.beginsAnew()
        }
    }

    func isQuiet() { state.withLockUnchecked { $0.isTalking = false } }

    /// It fell silent for nothing.
    func wasMistaken() {
        state.withLockUnchecked {
            $0.filter.wasMistaken()
            $0.isTalking = true
        }
    }

    /// Whether this sound can be cleaned. What macOS wants to hear can have another format.
    static func fits(_ format: AVAudioFormat) -> Bool { format.sampleRate == OwnVoiceFilter.sampleRate && format.channelCount == 1 && format.commonFormat == .pcmFormatFloat32 }

    /// On the thread of the microphone. Nil if there is not enough of it yet.
    func cleaned(_ buffer: AVAudioPCMBuffer, until: ContinuousClock.Instant) -> (buffer: AVAudioPCMBuffer, until: ContinuousClock.Instant)? {
        guard Self.fits(buffer.format), let channel = buffer.floatChannelData?[0] else { return (buffer, until) }
        let samples = Array(UnsafeBufferPointer(start: channel, count: Int(buffer.frameLength)))
        let heard = state.withLockUnchecked { state in
            let heard = state.filter.hear(samples, until: until)
            if state.isTalking, heard.knowsVoice || !state.isAloud, let ago = heard.begunBefore {
                state.isTalking = false
                tell(heard.until - ago)
            }
            return heard
        }
        guard !heard.samples.isEmpty, let clean = AVAudioPCMBuffer(pcmFormat: buffer.format, frameCapacity: AVAudioFrameCount(heard.samples.count)) else { return nil }
        clean.frameLength = AVAudioFrameCount(heard.samples.count)
        heard.samples.withUnsafeBufferPointer { samples in samples.baseAddress.map { clean.floatChannelData?[0].update(from: $0, count: samples.count) } }
        return (clean, heard.until)
    }

    private func tell(_ begun: ContinuousClock.Instant) { DispatchQueue.main.async { self.onOver?(begun) } }
}
