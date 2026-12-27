import CoreGraphics

/// Thrown by anything that reads a draw line. The line is then dropped.
struct MalformedLine: Error {}

enum DrawLine {
    /// The command in a whole line that starts with "@", or nil when any part of it is wrong or left over.
    static func piece(in line: String) -> Piece? {
        do {
            var fields = DrawFields(rest: try DrawTokenizer.tokens(in: line)[...])
            let name = try fields.word()
            let piece = try mathCommand(name, &fields).map(Piece.math)
                ?? .draw(try screenCommand(name, &fields) ?? boardCommand(name, &fields))
            return fields.isEmpty ? piece : nil
        } catch {
            return nil // The protocol asks for a malformed line to be dropped.
        }
    }

    private static func screenCommand(_ name: String, _ fields: inout DrawFields) throws -> DrawCommand? {
        switch name {
        case "@point":
            return .point(at: try fields.point(), label: fields.label(), screen: try fields.screen())
        case "@circle":
            return .circle(around: try fields.rect(), label: fields.label(), screen: try fields.screen())
        case "@box":
            return .box(around: try fields.rect(), label: fields.label(), screen: try fields.screen())
        case "@arrow":
            let (from, to) = (try fields.point(), try fields.point())
            return .arrow(from: from, to: to, label: fields.label(), screen: try fields.screen())
        case "@underline":
            let (at, width) = (try fields.point(), try fields.length())
            return .underline(at: at, width: width, label: fields.label(), screen: try fields.screen())
        case "@step":
            let number = try fields.stepNumber()
            return .step(number: number, at: try fields.point(), label: fields.label(), screen: try fields.screen())
        default:
            return nil
        }
    }

    private static func mathCommand(_ name: String, _ fields: inout DrawFields) throws -> MathCommand? {
        switch name {
        case "@board":
            return try fields.mathKind().map { .board(kind: $0, title: fields.label()) }
        case "@math":
            return .math(latex: try fields.latex(limit: MathLimits.lineLength), note: fields.label())
        case "@obj":
            let (id, row, col) = (try fields.word(), try fields.gridNumber(), try fields.gridNumber())
            return .obj(id: id, row: row, col: col, latex: try fields.latex(limit: MathLimits.symbolLength))
        case "@map":
            let (from, to, latex) = (try fields.word(), try fields.word(), try fields.optionalLatex())
            let style = try fields.mapStyle()
            return .map(from: from, to: to, latex: latex, kind: style.kind, side: style.side, bend: style.bend)
        case "@commute":
            return .commute(ids: try fields.corners())
        default:
            return nil
        }
    }

    private static func boardCommand(_ name: String, _ fields: inout DrawFields) throws -> DrawCommand {
        switch name {
        case "@board": return .board(kind: try fields.kind(), title: fields.label())
        case "@node":
            let (id, text) = (try fields.word(), try fields.visibleText())
            return .node(id: id, text: text, kind: try fields.isEmpty ? .step : fields.kind())
        case "@edge": return .edge(from: try fields.word(), to: try fields.word(), label: fields.label())
        case "@group": return .group(id: try fields.word(), title: try fields.text(), members: try fields.words())
        case "@bar": return .bar(label: try fields.visibleText(), value: try fields.number())
        case "@dot": return .dot(label: try fields.text(), x: try fields.number(), y: try fields.number())
        case "@col": return .col(title: try fields.text())
        case "@item": return .item(text: try fields.visibleText())
        case "@focus": return .focus(id: try fields.name())
        case "@clear": return .clear
        default: throw MalformedLine()
        }
    }
}
