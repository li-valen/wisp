import Foundation

/// The file through which Wisp can be reached: a socket that only its owner can open, and no port, so nothing from a network gets there.
public struct DoorAddress: Equatable, Sendable {
    /// Names another folder for `Wisp --mcp` and `Wisp --do`, for tests.
    public static let folderKey = "WISP_DOOR"
    public static let standard = DoorAddress(folder: URL.applicationSupportDirectory.appending(path: "Wisp/door", directoryHint: .notDirectory))

    public let folder: URL
    var path: String { folder.appending(path: "wisp.sock", directoryHint: .notDirectory).path }

    public init(folder: URL) { self.folder = folder }

    static func current(_ environment: [String: String] = ProcessInfo.processInfo.environment) -> DoorAddress {
        environment[folderKey].map { DoorAddress(folder: URL(filePath: $0)) } ?? .standard
    }

    /// Calls `use` with the address as the calls below want it.
    private func with(_ use: (UnsafePointer<sockaddr>, socklen_t) -> Int32) throws -> Int32 {
        var address = sockaddr_un()
        address.sun_family = sa_family_t(AF_UNIX)
        let name = Array(path.utf8CString)
        guard name.count <= MemoryLayout.size(ofValue: address.sun_path) else { throw DoorProblem.tooLongPath }
        withUnsafeMutableBytes(of: &address.sun_path) { room in name.withUnsafeBytes { room.copyMemory(from: $0) } }
        return withUnsafePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { use($0, socklen_t(MemoryLayout<sockaddr_un>.size)) }
        }
    }

    // MARK: - Wisp's side

    /// Makes the file and waits for others at it.
    func listen() throws -> Int32 {
        try makeFolder()
        guard try !isAnswered() else { throw DoorProblem.taken }
        // It is left over from a Wisp that ended without a word. Never anything but a socket.
        if let old = Self.look(at: path), old.st_mode & S_IFMT == S_IFSOCK { unlink(path) }
        let socket = try Self.socket()
        do {
            try Self.check(with { bind(socket, $0, $1) })
            // Nobody else gets into the folder in the meantime.
            try Self.check(chmod(path, 0o600))
            try Self.check(Darwin.listen(socket, 32))
            // Somebody may knock and go again before Wisp gets there.
            try Self.check(fcntl(socket, F_SETFL, O_NONBLOCK))
            return socket
        } catch {
            close(socket)
            throw error
        }
    }

    /// Only for the owner, also if it was there before, and never one that belongs to somebody else or is a link to elsewhere.
    private func makeFolder() throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        guard let now = Self.look(at: folder.path), now.st_mode & S_IFMT == S_IFDIR, now.st_uid == geteuid() else {
            throw DoorProblem.system("The folder \(folder.path) can't be used.")
        }
        try Self.check(chmod(folder.path, 0o700))
    }

    private func isAnswered() throws -> Bool {
        do {
            close(try connect())
            return true
        } catch DoorProblem.closed { return false }
    }

    func remove() { unlink(path) }

    // MARK: - The other side

    func connect() throws -> Int32 {
        guard let file = Self.look(at: path), file.st_mode & S_IFMT == S_IFSOCK else { throw DoorProblem.closed }
        guard file.st_uid == geteuid() else { throw DoorProblem.stranger }
        let socket = try Self.socket()
        do {
            guard try with({ Darwin.connect(socket, $0, $1) }) == 0 else {
                throw [ECONNREFUSED, ENOENT].contains(errno) ? DoorProblem.closed : .system(Self.reason())
            }
            guard Self.user(at: socket) == geteuid() else { throw DoorProblem.stranger }
            return socket
        } catch {
            close(socket)
            throw error
        }
    }

    // MARK: - Calls to macOS

    /// Not handed on to programs that Wisp starts, and a broken connection is an error and no signal that would end Wisp.
    private static func socket() throws -> Int32 {
        let socket = Darwin.socket(AF_UNIX, SOCK_STREAM, 0)
        try check(socket)
        prepare(socket)
        return socket
    }

    static func prepare(_ socket: Int32) {
        var yes: Int32 = 1
        _ = fcntl(socket, F_SETFD, FD_CLOEXEC)
        _ = setsockopt(socket, SOL_SOCKET, SO_NOSIGPIPE, &yes, socklen_t(MemoryLayout<Int32>.size))
    }

    /// Whose program is at the other end, as macOS says and not as that program does.
    static func user(at socket: Int32) -> uid_t? {
        var (user, group) = (uid_t(), gid_t())
        return getpeereid(socket, &user, &group) == 0 ? user : nil
    }

    static func process(at socket: Int32) -> pid_t? {
        var (process, size) = (pid_t(), socklen_t(MemoryLayout<pid_t>.size))
        return getsockopt(socket, SOL_LOCAL, LOCAL_PEERPID, &process, &size) == 0 ? process : nil
    }

    /// The thing itself, also if it is a link.
    private static func look(at path: String) -> stat? {
        var found = stat()
        return lstat(path, &found) == 0 ? found : nil
    }

    private static func check(_ result: Int32) throws {
        guard result >= 0 else { throw DoorProblem.system(reason()) }
    }

    private static func reason() -> String { "macOS did not allow it: \(String(cString: strerror(errno)))." }
}
