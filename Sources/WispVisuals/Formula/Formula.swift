import Foundation

/// A formula as Claude wrote it, read once. Two are equal when they are written alike.
///
///     x^2-1    sin(2x)/x    f(1+h)    f'(a)    sum(k,0,n,x^k/k!)    u+2v    T(u)
///
/// Numbers, names of things on the board, `+ - * / ^ !`, brackets, the functions in `Function`, `sum`, `dot`, `det` and `len`. Angles
/// are in radians. Nothing in it can be run as code.
public struct Formula: Equatable, Sendable {
    public static let longest = 160

    public let source: String
    let node: FormulaNode

    public init(_ source: String) throws {
        try self.init(source, FormulaParser.node(from: Self.tokens(in: source)[...]))
    }

    init(_ source: String, _ node: FormulaNode) throws {
        guard node.size <= Self.longest else { throw FormulaError.tooLong }
        (self.source, self.node) = (source, node)
    }

    static func tokens(in source: String) throws -> [FormulaToken] {
        guard source.count <= longest else { throw FormulaError.tooLong }
        return try FormulaLexer.tokens(in: source)
    }

    public static func == (left: Formula, right: Formula) -> Bool { left.source == right.source }

    /// The names it uses, without those that are built in.
    var names: Set<String> { node.freeNames }

    /// The value of a formula without names, such as `2pi`.
    public var constant: Double? {
        // No value is a proper answer here, and whoever needs the reason compiles it with its board.
        guard names.isSubset(of: [FormulaWords.epsilon]), let program = try? FormulaCompiler.number(node, in: FormulaScope()) else { return nil }
        let value = program.value(slots: [])
        return value.isFinite ? value : nil
    }
}
