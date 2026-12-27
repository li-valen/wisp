import CoreGraphics
import XCTest
@testable import WispDiagram

final class DebugTests: XCTestCase {
    func testDescribeStubborn() {
        var random = SeededRandom(seed: 55)
        for round in 0 ..< 400 {
            let diagram = Diagram.random(using: &random)
            let size = CGSize(width: .random(in: 400 ... 1400, using: &random), height: .random(in: 320 ... 900, using: &random))
            let laidOut = DiagramLayout.layout(diagram, in: size, typesetter: BoxTypesetter())
            let found = problems(in: laidOut)
            guard !found.isEmpty else { continue }
            print("ROUND \(round) scale \(laidOut.scale) \(found)")
            print(diagram.objects.map { "@obj \($0.id) \($0.row) \($0.col) \"\($0.latex)\"" }.joined(separator: "; "))
            print(diagram.maps.map { "@map \($0.from) \($0.to) \"\($0.latex)\" \($0.kind) bend \($0.bend)" }.joined(separator: "; "))
        }
    }
}
