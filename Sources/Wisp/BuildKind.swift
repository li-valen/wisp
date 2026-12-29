import Foundation

/// What this copy of Wisp was built for. `scripts/build.sh --share` says it in Info.plist.
struct BuildKind: Equatable {
    static let planKey = "WispOffersPlan"
    static let main = BuildKind(info: Bundle.main.infoDictionary ?? [:])

    /// Whether Claude can also be reached with the sign-in of a Claude plan. Only whoever builds Wisp for themselves has that.
    let offersPlan: Bool

    init(info: [String: Any]) { offersPlan = info[Self.planKey] as? Bool ?? true }
}
