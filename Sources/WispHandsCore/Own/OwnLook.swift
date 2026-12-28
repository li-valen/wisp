import Foundation

// For steps that somebody outside of Wisp writes, such as Claude Code: what they see, and their lines.

extension ElementListing {
    /// The list for somebody who may act on it later, with `OwnSteps`. Changes nothing until then.
    /// - Parameter place: Where steps have led to. Nil for what the person has in front.
    public func list(in place: FrontApp?) async throws -> ElementList {
        guard let place else { return try await preview(isNew: true) }
        await work(in: place)
        do {
            let list = try await preview(isNew: false)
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

    /// All that is needed to act on it later.
    public var withoutPictures: ScreenLook {
        ScreenLook(pictures: pictures.map { HandsPicture(jpeg: Data(), label: $0.label, screen: $0.screen) }, screens: screens, list: list)
    }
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
