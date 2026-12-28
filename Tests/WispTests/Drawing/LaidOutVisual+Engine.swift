import WispVisuals
@testable import Wisp
@testable import WispCanvas

/// What the engine keeps to itself about a sheet, for the tests of boards that are one.
extension LaidOutVisual {
    var spokenSummary: String { sheet?.spokenSummary ?? "" }
    var content: [InkElement] { sheet?.content ?? [] }

    func keepsPlaces(of old: LaidOutVisual) -> Bool {
        guard let sheet, let old = old.sheet else { return false }
        return sheet.keepsPlaces(of: old)
    }
}
