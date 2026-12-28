import AppKit
import WispCore

/// Looks where all windows are, twice a second while something is marked and never otherwise. It learns their numbers, places and
/// apps, and what the windows with marks are called. macOS asks for no permission because of it.
@MainActor
final class WindowWatch {
    /// All windows on the screens, the frontmost first, and those of the numbers that are not on a screen now. Nil when that cannot be found out.
    typealias Look = @Sendable (Set<UInt32>) -> [DeskWindow]?

    static let pause: Duration = .milliseconds(500)

    var onLook: (([DeskWindow]) -> Void)?
    /// The windows with marks, which are missed when they are gone.
    var numbers: () -> Set<UInt32> = { [] }
    private let look: Look
    private let clock: any Clock<Duration>
    private var work: Task<Void, Never>?

    init(clock: any Clock<Duration> = ContinuousClock(), look: @escaping Look = { WindowWatch.desk(asking: $0) }) {
        (self.clock, self.look) = (clock, look)
    }

    deinit { work?.cancel() }

    var isOn: Bool { work != nil }

    /// Turning it on looks at once, also when it is on already: something was marked, or another app has come to the front.
    func set(isOn: Bool) {
        work?.cancel()
        work = isOn ? Task { [weak self, clock] in
            while !Task.isCancelled {
                await self?.lookOnce()
                // Sleeping only fails when this was cancelled.
                do { try await clock.sleep(for: Self.pause) } catch { return }
            }
        } : nil
    }

    func lookAgain() { if isOn { set(isOn: true) } }

    private func lookOnce() async {
        let (look, numbers) = (look, numbers())
        let windows = await Task.detached(priority: .utility) { look(numbers) }.value
        guard !Task.isCancelled, let windows else { return }
        onLook?(windows)
    }

    // MARK: - The desk of this Mac

    /// In AppKit global coordinates.
    nonisolated static func desk(asking numbers: Set<UInt32>) -> [DeskWindow]? {
        let height = CGDisplayBounds(CGMainDisplayID()).height
        let options: CGWindowListOption = [.optionOnScreenOnly, .excludeDesktopElements]
        guard let list = CGWindowListCopyWindowInfo(options, kCGNullWindowID) as? [[String: Any]] else { return nil }
        let shown = list.compactMap { window(from: $0, height, numbers) }
        return shown + descriptions(of: numbers.subtracting(shown.map(\.number))).compactMap { window(from: $0, height, numbers) }
    }

    /// Also of windows that are minimized, hidden or on another desktop. `.optionIncludingWindow` leaves most of those out.
    private nonisolated static func descriptions(of numbers: Set<UInt32>) -> [[String: Any]] {
        guard !numbers.isEmpty else { return [] }
        var pointers = numbers.map { UnsafeRawPointer(bitPattern: UInt($0)) }
        return CGWindowListCreateDescriptionFromArray(CFArrayCreate(nil, &pointers, pointers.count, nil)) as? [[String: Any]] ?? []
    }

    /// An ordinary window of another app that can be seen. Nil for menus, the Dock, the menu bar and Wisp's own.
    /// The title only of those that were asked for. Without the permission to record the screen macOS leaves it out.
    private nonisolated static func window(from entry: [String: Any], _ height: CGFloat, _ asked: Set<UInt32>) -> DeskWindow? {
        guard entry[kCGWindowLayer as String] as? Int == 0, let process = entry[kCGWindowOwnerPID as String] as? Int32, process != getpid(),
              entry[kCGWindowAlpha as String] as? Double ?? 1 > 0, let number = entry[kCGWindowNumber as String] as? UInt32,
              let bounds = entry[kCGWindowBounds as String] as? NSDictionary, let frame = CGRect(dictionaryRepresentation: bounds) else { return nil }
        let place = CGRect(x: frame.minX, y: height - frame.maxY, width: frame.width, height: frame.height)
        return DeskWindow(
            number: number, process: process, frame: place, isOnScreen: entry[kCGWindowIsOnscreen as String] as? Bool ?? false,
            title: asked.contains(number) ? entry[kCGWindowName as String] as? String : nil
        )
    }
}
