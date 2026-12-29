import WispCore

/// The models that a provider has, as far as anybody has asked.
enum OtherList: Equatable {
    case none, loading
    case loaded([OtherModel])
    case failed(String)

    var models: [OtherModel] {
        if case let .loaded(models) = self { return models }
        return []
    }

    /// Those that can see the screen and talk about it, as far as the provider says.
    var offered: [OtherModel] { models.filter { $0.talks && $0.seesPictures != false } }
}

/// Which other model is chosen, and what is known about it. It counts only while `ConnectionKind.other` is on.
struct OtherState: Equatable {
    var provider = OtherProvider.openAI
    /// What the person typed, for `OtherProvider.own`.
    var ownAddress: ServerAddress?
    var model: OtherModel?
    /// For the server that is chosen, and for no other.
    var key: KeyStatus = .missing
    var list = OtherList.none

    var address: ServerAddress? { provider.address ?? ownAddress }

    /// What has to be set up before a question can be asked.
    var missing: OtherError? {
        let reason: OtherError.Reason? =
            if address == nil { .noAddress }
            else if provider.keyUse == .needed, key == .missing { .missingKey }
            else if model == nil { .noModel }
            else if model?.seesPictures == false { .noPictures }
            else { nil }
        return reason.map { OtherError($0, provider: provider) }
    }
}
