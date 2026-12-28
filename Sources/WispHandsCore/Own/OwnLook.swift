import Foundation

// For steps that somebody outside of Wisp writes, such as Claude Code: what they see, and their lines.

extension ElementListing {
    /// The list for somebody who may act on it later, with `OwnSteps`. Changes nothing until then.
    /// - Parameters:
    ///   - place: Where steps have led to. Nil for what the person has in front.
    ///   - shown: Called with the list as long as that window is kept awake. A picture that is taken later may show the past.
    public func list(in place: FrontApp?, _ shown: (ElementList) async throws -> Void = { _ in }) async throws -> ElementList {
        guard let place else {
            let list = try await preview(isNew: true)
            try await shown(list)
            return list
        }
        await work(in: place)
        do {
            let list = try await preview(isNew: false)
            try await shown(list)
            await work(in: nil)
            return list
        } catch {
            await work(in: nil)
            throw error
        }
    }
}

extension ScreenLook {
    /// The list as Claude gets it, marked as material. Nil when nothing is known about the screen.
    public var controls: String? { HandsPrompt.controls(list, on: screens) }

    /// Where the person is, if that is not where the steps are done, and what that means for the next ones.
    public var whereabouts: String? { HandsPrompt.whereabouts(self) }

    /// All that is needed to act on it later.
    public var withoutPictures: ScreenLook { with(pictures.map { HandsPicture(jpeg: Data(), label: $0.label, screen: $0.screen) }, on: screens) }
}

extension HandLine {
    public struct Unreadable: Error, Equatable {
        /// Which line, from 1.
        public let number: Int
    }

    /// Lines as in HANDS.md, section 1, without the mark in front of them. All of them or none. Reading a page and `done` are no steps here.
    public static func steps(in lines: [String]) throws -> [HandStep] {
        try lines.enumerated().map { index, line in
            let words = line.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: "\n", with: "\\n")
            guard let step = step(in: "\(StepMark.plain.text) \(words)") else { throw Unreadable(number: index + 1) }
            if case .done = step.command { throw Unreadable(number: index + 1) }
            return step
        }
    }
}

extension HandCommand {
    /// Whether it means something that was seen before.
    public var isAboutALook: Bool { hasTarget }
}
