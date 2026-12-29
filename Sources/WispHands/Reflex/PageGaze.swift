import Foundation
import WispHandsCore

/// Asks a page again and again where its things are, by the same Apple event as `BrowserLine`. Blocks, so it needs a thread of its own. It never makes macOS ask
/// the person, and never changes the browser's switch: without the two there simply is no answer.
public final class PageGaze: @unchecked Sendable {  // only one thread uses it
    /// A page that is busy for that long is not worth waiting for.
    private static let patience: TimeInterval = 0.25
    private static let mostTimeouts = 2

    private let page: ReflexPage
    private let line: BrowserLine
    private let script: String
    private var isAllowed: Bool?
    private var timeouts = 0

    public convenience init(_ page: ReflexPage) { self.init(page, line: .live) }

    init(_ page: ReflexPage, line: BrowserLine) {
        (self.page, self.line) = (page, line)
        script = PageLook(address: page.address).call(PageEyes.source)
    }

    /// Nil if the page says nothing: the switch is off, nobody may ask, it is a canvas, or another page is in front.
    public func look() -> PageSight? {
        guard timeouts < Self.mostTimeouts, mayAsk() else { return nil }
        do {
            let answer = try BrowserEvent.answer(in: try line.send(BrowserEvent.run(script, in: page.kind, page.process), Self.patience), from: page.kind)
            timeouts = 0
            guard let sight = PageSight(answer), sight.isTelling else { return nil }
            return sight
        } catch {
            note(error)
            return nil
        }
    }

    private func mayAsk() -> Bool {
        if let isAllowed { return isAllowed }
        let answer = line.permission(page.process, false) == noErr
        isAllowed = answer
        return answer
    }

    /// The script is as Wisp wrote it, and the browser says no to all of them: nobody asks a second time.
    private func note(_ error: any Error) {
        let trouble = error as? PageTrouble ?? BrowserEvent.trouble((error as NSError).code, page.kind)
        if trouble == .tookTooLong { timeouts += 1 } else if [.settingOff, .notAllowed, .unanswered, .refused].contains(trouble) { isAllowed = false }
    }
}
