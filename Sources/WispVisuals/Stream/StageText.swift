import WispCanvas

/// A stage as text: the lines of the stream that make it. Claude gets no picture of a board, so this is what a later question such as
/// "make it a rotation" or "add the eigenvectors" is asked with, and the names in it are what the answer changes.
public enum StageText {
    public static func lines(of stage: Stage) -> [String] {
        let view = stage.view.map { " " + ([$0.x, $0.y] + ($0.below.map { [$0] } ?? [])).map(range).joined(separator: " ") } ?? ""
        let mark = stage.mark == .still ? "" : " " + stage.mark.rawValue
        let axes = stage.xName.isEmpty && stage.yName.isEmpty ? [] : ["@axis \(quoted(stage.xName)) \(quoted(stage.yName))"]
        return ["@board \(stage.kind.rawValue) \(quoted(stage.title))" + view + mark] + axes + colored(stage.things).map(line) + stage.steps.map(line)
    }

    /// A thing gets its color from what is there when it arrives. Once something has gone, or has asked for a color that was taken long before, reading
    /// the lines would give another one, and a board from the shelf would have changed. Then the color is written down, until all of them are right.
    private static func colored(_ things: [Thing]) -> [Thing] {
        let read = things.reduce(Stage(kind: .sketch)) { $0.applying(.put($1)) }.things
        let wrong = Set(zip(things, read).filter { $0.tint != $1.tint }.map(\.0.id))
        guard !wrong.isEmpty else { return things }
        return colored(things.map { thing in
            guard wrong.contains(thing.id) else { return thing }
            let look = Look(tint: thing.tint, isDashed: thing.look.isDashed, isFaint: thing.look.isFaint, isBelow: thing.look.isBelow)
            return Thing(id: thing.id, shape: thing.shape, label: thing.label, look: look)
        })
    }

    /// What goes in front of a question about a stage. `position` is where the user left the movement, or nil at the end.
    public static func note(for stage: Stage, unread: [LiveVisual.Unread] = [], problems: [StageProblem] = [], stoppedAt step: Int? = nil) -> String {
        let place = step.map { ["The user has stopped the movement at step \($0 + 1)."] } ?? []
        let missing = unread.map { "Not drawn, because \($0.reason): \($0.line)" } + problems.map { "Not drawn, because \($0.reason): \($0.id)" }
        return (["The board that is open now, as draw lines:"] + lines(of: stage) + place + missing).joined(separator: "\n")
    }

    /// Every name and word on the stage, to tell whether a question is about it.
    public static func names(on stage: Stage) -> [String] {
        [stage.title, stage.xName, stage.yName] + stage.things.flatMap { [$0.label, $0.id] } + stage.steps.map(\.caption)
    }

    // MARK: - Lines

    static func line(_ thing: Thing) -> String {
        joined(["@put", thing.id, words(of: thing.shape), thing.label.isEmpty ? "" : quoted(thing.label), thing.look.tint?.rawValue ?? "",
                thing.look.isDashed ? "dashed" : "", thing.look.isFaint ? "faint" : "", thing.look.isBelow ? "below" : ""])
    }

    static func line(_ step: Step) -> String {
        joined(["@move", words(of: step.motion), step.caption.isEmpty ? "" : quoted(step.caption), step.pace?.rawValue ?? "", step.isTogether ? "with" : ""])
    }

    private static func words(of shape: ThingShape) -> String {
        switch shape {
        case let .formula(formula, span): return joined([formula.source, span?.source ?? ""])
        case let .pair(across, up, span): return joined([across.source + "," + up.source, span?.source ?? ""])
        case let .equation(formula): return formula.source
        case let .arrow(from, to): return joined(["arrow", from?.source ?? "", to.source])
        case let .line(places): return "line " + joined(places.map(\.source))
        case let .path(places): return "path " + joined(places.map(\.source))
        case let .polygon(places): return "polygon " + joined(places.map(\.source))
        case let .blob(places): return "blob " + joined(places.map(\.source))
        case let .circle(center, radius): return "circle \(center.source) \(radius.source)"
        case let .angle(first, corner, last): return "angle \(first.source) \(corner.source) \(last.source)"
        case let .area(top, bottom, span): return joined(["area", top.source, bottom?.source ?? "", span.source])
        case let .bars(formula, span, count, rule): return joined(["bars", formula.source, span.source, count.source, rule == .mid ? "" : rule.rawValue])
        case let .text(place): return "text " + place.source
        case let .matrix(a, b, c, d): return "matrix \(a.source),\(b.source) \(c.source),\(d.source)"
        case let .span(place): return "span " + place.source
        case let .stamp(name, place, size): return joined(["stamp", name, place.source, size?.source ?? ""])
        }
    }

    private static func words(of motion: Motion) -> String {
        switch motion {
        case let .trace(ids): return "trace " + joined(ids)
        case let .show(ids): return "show " + joined(ids)
        case let .slide(id, from): return "slide \(id) \(from.source)"
        case let .turn(ids, degrees, about): return joined(["turn", joined(ids), degrees.source, about?.source ?? ""])
        case let .flip(ids, first, second): return "flip \(joined(ids)) \(first.source) \(second.source)"
        case let .run(id, from): return "run \(id) \(from.source)"
        case let .apply(id): return "apply " + id
        case let .morph(id, from): return "morph \(id) \(from)"
        }
    }

    private static func joined(_ words: [String]) -> String { words.filter { !$0.isEmpty }.joined(separator: " ") }
    private static func quoted(_ text: String) -> String { ReplySplitter.quoted(text) }
    private static func range(_ range: ClosedRange<Double>) -> String { StageNumber.short(range.lowerBound) + ".." + StageNumber.short(range.upperBound) }
}
