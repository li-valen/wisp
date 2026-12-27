import CoreMedia
import LiveWatchCore
import ScreenCaptureKit

/// Understands what ScreenCaptureKit writes next to each sample: whether there is a new picture, when it was shown and what was
/// drawn.
struct SampleReader {
    /// The `displayTime` of the last picture.
    private let lastShown: UInt64?

    init() {
        self.init(lastShown: nil)
    }

    private init(lastShown: UInt64?) {
        self.lastShown = lastShown
    }

    /// No event if the sample says nothing about how the display looks: it is dark, or the capture is suspended. The end of a
    /// stream is not read here, because only the delegate hears the reason for it.
    func reading(_ sample: CMSampleBuffer) -> (SampleReader, StreamEvent?) {
        let list = CMSampleBufferGetSampleAttachmentsArray(sample, createIfNecessary: false) as? [[SCStreamFrameInfo: Any]]
        let info = list?.first ?? [:]
        let shown = (info[.displayTime] as? NSNumber)?.uint64Value
        switch (info[.status] as? Int).flatMap(SCFrameStatus.init(rawValue:)) {
        case .complete, .started:
            guard let buffer = sample.imageBuffer else { return (self, nil) }
            let event = StreamEvent.picture(buffer, at: shown.map(HostTime.instant(ofTicks:)), row: Self.firstRow(of: info))
            return (SampleReader(lastShown: shown), event)
        case .idle:
            // With the time of the last picture it would say nothing. Then the moment it arrived has to do.
            return (self, .still(at: shown == lastShown ? nil : shown.map(HostTime.instant(ofTicks:))))
        default:
            return (self, nil)
        }
    }

    private static func firstRow(of info: [SCStreamFrameInfo: Any]) -> Int {
        let drawn = info[.dirtyRects] as? [Any] ?? []
        let tops = drawn.compactMap { area -> CGFloat? in
            if let value = area as? NSValue { return value.rectValue.minY }
            guard let written = area as? NSDictionary else { return nil }
            return CGRect(dictionaryRepresentation: written as CFDictionary)?.minY
        }
        return tops.min().flatMap { Int(exactly: $0.rounded(.down)) } ?? 0
    }
}
