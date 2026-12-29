/// A line with which Claude writes a guide: one step after the other, each shown when the one before is done. None of them is ever read out.
public enum GuideLine: Equatable, Sendable {
    /// `@guide "Export as PDF"`: what all of it is for, once.
    case goal(String)
    /// `@until click or see "Export To"`: how the step before it is known to be done. One of these is enough.
    case until([GuideEnd])
    /// `@next click item "Export To" "Now Export To, further down."`: a step that comes later.
    case next(ForeseenStep)

    /// Nil for every other line. No line is one yet.
    public init?(_ line: String) { return nil }
}

/// How a step is known to be done.
public enum GuideEnd: Equatable, Sendable {
    case click, double, right
    /// Its field holds something, and the person is done with it.
    case type
    /// A control or a window with this name is there, or is not there any more.
    case see(String), gone(String)
    /// Something was dragged, cut or drawn, which only a picture can tell.
    case hand
    /// Only the person can know it.
    case said
}

/// A step that Claude knows ahead of time. It is looked for by its kind and name, and never by a place.
public struct ForeseenStep: Equatable, Sendable {
    public let ends: [GuideEnd]
    /// As in the list of controls: "item", "button". `ElementKind` in WispHandsCore knows them.
    public let kind: String
    public let name: String
    /// What is said with it.
    public let words: String

    public init(ends: [GuideEnd], kind: String, name: String, words: String) {
        (self.ends, self.kind, self.name, self.words) = (ends, kind, name, words)
    }
}

/// A part of a streamed answer: what goes on to the screen and the voice, or a line of a guide.
public enum GuidePiece: Equatable, Sendable {
    /// Never empty, and may stop anywhere.
    case text(String)
    case line(GuideLine)
}

/// Takes the lines of a guide out of a streamed answer. Where the stream was cut never changes the result.
public struct GuideSplitter: Sendable {
    public init() {}

    /// Returns the splitter to use for the next piece, and what is certain by now.
    public func appending(_ chunk: String) -> (GuideSplitter, [GuidePiece]) { (self, chunk.isEmpty ? [] : [.text(chunk)]) }

    /// What is left at the end of the answer.
    public func finish() -> [GuidePiece] { [] }
}
