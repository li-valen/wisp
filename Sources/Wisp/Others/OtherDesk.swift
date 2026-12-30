import Combine
import Foundation
import WispCore

/// Keeps which other model is chosen, its address and its key, and asks the provider what there is.
///
/// Nothing is sent to anybody before the person has chosen them, and a key only ever goes to the server that it was saved for: each has an entry of its own in
/// the Keychain, named by its address.
@MainActor
final class OtherDesk: ObservableObject {
    private enum Setting {
        static let provider = "otherProvider", address = "otherAddress"
        static func model(at place: String) -> String { "otherModel \(place)" }
    }

    @Published private(set) var state: OtherState

    private let defaults: UserDefaults
    private let keys: @Sendable (String) -> KeyStore
    private let client: OtherClient
    private var savedKey: SavedKey?
    private var listing: Task<Void, Never>?, looking: Task<Void, Never>?, opening: Task<Void, Never>?, keyCheck: Task<Void, Never>?

    init(
        defaults: UserDefaults = .standard, keys: @escaping @Sendable (String) -> KeyStore = { .keychain(for: $0) }, client: OtherClient = OtherClient()
    ) {
        (self.defaults, self.keys, self.client) = (defaults, keys, client)
        state = OtherState(
            provider: defaults.string(forKey: Setting.provider).flatMap(OtherProvider.init) ?? .openAI,
            // One that is damaged is typed again.
            ownAddress: defaults.string(forKey: Setting.address).flatMap { try? ServerAddress($0) }
        )
        meet()
    }

    var connection: OtherConnection { OtherConnection(state: state, savedKey: savedKey, client: client) }

    // MARK: - Choosing

    /// The person has turned to other models.
    func open() {
        loadKey()
        opening?.cancel()
        opening = Task {
            await finishKeyCheck()
            if !Task.isCancelled { loadModels() }
        }
    }

    /// They have turned away, and nothing more is asked.
    func close() { stopAsking() }

    func choose(_ provider: OtherProvider) {
        guard provider != state.provider else { return }
        defaults.set(provider.rawValue, forKey: Setting.provider)
        state.provider = provider
        meet()
        open()
    }

    /// Takes the address of a server of their own. Throws `ServerAddress.Problem`.
    func use(address text: String) throws {
        let address = try ServerAddress(text)
        defaults.set(address.url.absoluteString, forKey: Setting.address)
        state.ownAddress = address
        meet()
        open()
    }

    /// Goes on with what is known about the server that is chosen now.
    private func meet() {
        stopAsking()
        let place = state.address?.place
        savedKey = place.map { SavedKey(store: keys($0), check: SavedKey.trimmedForOthers) }
        let model = place.flatMap { defaults.data(forKey: Setting.model(at: $0)) }.flatMap { try? JSONDecoder().decode(OtherModel.self, from: $0) }
        (state.model, state.key, state.list) = (model, .missing, .none)
    }

    private func stopAsking() {
        listing?.cancel()
        looking?.cancel()
        opening?.cancel()
        (listing, looking, opening) = (nil, nil, nil)
        if state.list == .loading { state.list = .none }
    }

    // MARK: - The key

    /// Finds out whether there is one, without keeping it. Only after something that the person did, or at launch.
    func loadKey() {
        guard state.provider.keyUse != .none, let savedKey else { return }
        let reading = savedKey.startReading()
        state.key = savedKey.status
        keyCheck = Task {
            _ = await reading.result  // `status` says what went wrong
            if savedKey === self.savedKey { state.key = savedKey.status }
        }
    }

    func finishKeyCheck() async { await keyCheck?.value }

    /// Asks the server about the key and saves it unless it is refused.
    /// - Returns: What the person should know although it is saved.
    func save(key: String) async throws -> String? {
        guard let savedKey, let address = state.address else { throw ClaudeError.other(OtherError(.noAddress, provider: state.provider)) }
        let key = try SavedKey.trimmedForOthers(key), provider = state.provider
        let doubt = try await doubt(about: ChatServer(provider: provider, address: address, key: key))
        try Task.checkCancellation()
        try savedKey.save(key)
        // They may have turned to another one meanwhile. The key is saved for the one that it was typed for.
        guard savedKey === self.savedKey else { return nil }
        state.key = savedKey.status
        opening?.cancel()  // or it would ask for the list as well
        loadModels()
        return doubt.map { "The key is saved, but it could not be checked. \($0)" }
    }

    /// Nil if the key is good. Throws if it is not.
    private func doubt(about server: ChatServer) async throws -> String? {
        do {
            _ = try await client.load(try ChatRequestBuilder.keyCheck(of: server) ?? ChatRequestBuilder.models(of: server), from: server)
            return nil
        } catch let error as ClaudeError {
            switch error.alike {
            case .badKey: throw ClaudeError.other(OtherError(.badKey, provider: server.provider))
            case .lowCredit, .rateLimited: return nil  // the key itself is good
            default: return error.localizedDescription
            }
        }
    }

    func removeKey() throws {
        try savedKey?.remove()
        state.key = .missing
        stopAsking()
        state.list = .none
    }

    // MARK: - Models

    /// Asks for the list, if it can be asked for.
    func loadModels() {
        guard let server = state.address, state.provider.keyUse != .needed || state.key != .missing else { return }
        listing?.cancel()
        state.list = .loading
        listing = Task { [connection, provider = state.provider, client] in
            let list: OtherList
            do {
                let server = try await connection.server(at: server)
                list = .loaded(try OtherModel.list(in: try await client.load(try ChatRequestBuilder.models(of: server), from: server), from: provider))
            } catch is OtherModel.NoList {
                list = .failed("The server sent no list of models. Type the name of one.")
            } catch { list = .failed(error.localizedDescription) }
            guard !Task.isCancelled else { return }
            state.list = list
            refreshSight()
        }
    }

    /// The list may know more about the model that was chosen before.
    private func refreshSight() {
        guard let model = state.model, let known = state.list.models.first(where: { $0.id == model.id }), known.seesPictures != nil, known != model else { return }
        keep(known)
    }

    /// Takes a model from the list, or one that was typed.
    func pick(_ name: String) {
        let id = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !id.isEmpty else { return }
        let model = state.list.models.first { $0.id == id } ?? OtherModel(id: id)
        keep(model)
        if model.seesPictures == nil { lookUp(model) }
    }

    private func keep(_ model: OtherModel) {
        state.model = model
        guard let place = state.address?.place, let data = try? JSONEncoder().encode(model) else { return }
        defaults.set(data, forKey: Setting.model(at: place))
    }

    /// Ollama and LM Studio say what a model can do when they are asked. If they don't, the first question finds out.
    private func lookUp(_ model: OtherModel) {
        looking?.cancel()
        guard let address = state.address else { return }
        looking = Task { [connection, provider = state.provider, client] in
            guard let server = try? await connection.server(at: address), let request = try? ChatRequestBuilder.abilities(of: model.id, at: server),
                  let data = try? await client.load(request, from: server), let sees = OtherModel.seesPictures(model.id, in: data, from: provider),
                  !Task.isCancelled, state.model == model else { return }
            keep(model.seeing(sees))
        }
    }

    /// Waits for whatever is being asked. For tests.
    func settle() async {
        await opening?.value
        await listing?.value
        await looking?.value
    }
}
