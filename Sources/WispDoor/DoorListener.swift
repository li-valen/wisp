import Foundation

/// One program that came in. It can ask several things at once.
public final class DoorGuest: Identifiable, Sendable {
    public let id = UUID()
    /// Its process, as macOS says.
    public let process: pid_t?
    private let channel: DoorChannel

    init(process: pid_t?, channel: DoorChannel) { (self.process, self.channel) = (process, channel) }

    public func answer(_ answer: DoorAnswer) {
        do { channel.send(try JSONEncoder().encode(answer)) } catch { channel.close() }  // or it would wait for ever
    }

    func close() { channel.close() }
}

/// Wisp's side of the door. Nothing of it exists while the switch is off, and it does nothing while nobody knocks.
public final class DoorListener: @unchecked Sendable {  // everything that changes is only touched on `queue`
    public enum News: Sendable {
        case call(DoorCall, DoorGuest)
        case left(DoorGuest)
    }

    private static let mostGuests = 32
    private static let updated = "This Wisp does not know that. It was probably updated, so start Claude Code again."

    private let address: DoorAddress
    private let isFriend: @Sendable (uid_t) -> Bool
    private let tell: @Sendable (News) -> Void
    private let queue = DispatchQueue(label: "wisp.door")
    private let knocks: DispatchSourceRead
    private var guests: [UUID: DoorGuest] = [:]
    private var isClosed = false

    /// - Parameters:
    ///   - isFriend: Whether programs of this user may come in. Only the one that Wisp runs as.
    ///   - tell: Called on a queue of its own, in the order in which things happen.
    public init(
        at address: DoorAddress, isFriend: @escaping @Sendable (uid_t) -> Bool = { $0 == geteuid() }, tell: @escaping @Sendable (News) -> Void
    ) throws {
        (self.address, self.isFriend, self.tell) = (address, isFriend, tell)
        let socket = try address.listen()
        knocks = DispatchSource.makeReadSource(fileDescriptor: socket, queue: queue)
        knocks.setCancelHandler { Darwin.close(socket) }
        knocks.setEventHandler { [weak self] in self?.letIn(at: socket) }
        knocks.resume()
    }

    deinit { knocks.cancel() }

    /// Sends everybody away. Nobody can come in once this returns.
    public func close() {
        queue.sync {
            guard !isClosed else { return }
            isClosed = true
            address.remove()
            knocks.cancel()
            guests.values.forEach { $0.close() }
        }
    }

    private func letIn(at door: Int32) {
        let socket = accept(door, nil, nil)
        guard socket >= 0 else { return }  // whoever knocked has gone again
        DoorAddress.prepare(socket)
        guard !isClosed, guests.count < Self.mostGuests, let user = DoorAddress.user(at: socket), isFriend(user) else {
            Darwin.close(socket)
            return
        }
        let me = Knocked()
        let channel = DoorChannel(socket, on: queue, longest: DoorChannel.longestCall) { [weak self] in
            self?.take($0, from: me.guest)
        } onEnd: { [weak self] in self?.left(me.guest) }
        let guest = DoorGuest(process: DoorAddress.process(at: socket), channel: channel)
        me.guest = guest
        guests[guest.id] = guest
        channel.open()
    }

    private func take(_ line: Data, from guest: DoorGuest?) {
        guard let guest else { return }
        let reader = JSONDecoder()
        if let call = try? reader.decode(DoorCall.self, from: line) { return tell(.call(call, guest)) }
        // Not a word that this version knows.
        guard let call = try? reader.decode(CallNumber.self, from: line) else { return guest.close() }
        guest.answer(DoorAnswer(call: call.id, parts: [.text(Self.updated)], hasFailed: true))
    }

    private func left(_ guest: DoorGuest?) {
        guard let guest, guests.removeValue(forKey: guest.id) != nil else { return }
        tell(.left(guest))
    }

    private struct CallNumber: Decodable { let id: Int }

    /// The channel is made before the guest that it belongs to.
    private final class Knocked: @unchecked Sendable { weak var guest: DoorGuest? }
}
