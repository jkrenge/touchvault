import AppKit
import Darwin
import Foundation
import Security

// One process per unlocked profile. The public socket never accepts credentials.
struct Agent {
    let path: String
    let name: String

    init(_ profile: String) throws {
        guard Runtime.valid(profile) else { throw Failure("Invalid profile name.") }
        name = profile
        path = Runtime.root + "/" + name
    }

    func endpoint(_ server: Bool) throws -> Int32 {
        let fd = socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0 else { throw Failure("Socket unavailable.") }
        var address = sockaddr_un()
        address.sun_family = sa_family_t(AF_UNIX)
        let size = socklen_t(MemoryLayout<sockaddr_un>.size)
        address.sun_len = UInt8(size)
        guard path.utf8.count < MemoryLayout.size(ofValue: address.sun_path) else {
            close(fd)
            throw Failure("Socket path too long.")
        }
        withUnsafeMutableBytes(of: &address.sun_path) { path.utf8CString.withUnsafeBytes($0.copyMemory) }
        let result = withUnsafePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                server ? bind(fd, $0, size) : connect(fd, $0, size)
            }
        }
        if result != 0 {
            let code = errno
            close(fd)
            if !server && (code == ENOENT || code == ECONNREFUSED) { return -1 }
            throw Failure("Cannot connect to local session (\(code)).")
        }
        return fd
    }

    func secure(_ fd: Int32) throws {
        var uid = uid_t(), gid = gid_t()
        var limit = timeval(tv_sec: 2, tv_usec: 0)
        let size = socklen_t(MemoryLayout.size(ofValue: limit))
        guard getpeereid(fd, &uid, &gid) == 0, uid == getuid(),
              setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &limit, size) == 0,
              setsockopt(fd, SOL_SOCKET, SO_SNDTIMEO, &limit, size) == 0
        else { throw Failure("Cannot verify local connection.") }
    }

    func idle() throws -> Bool {
        let file = open(path + ".lock", O_RDONLY | O_NOFOLLOW | O_CLOEXEC)
        if file < 0 && errno == ENOENT { return true }
        guard file >= 0 else { throw Failure("Cannot verify session state.") }
        defer { close(file) }
        return flock(file, LOCK_SH | LOCK_NB) == 0
    }

    func request(_ command: UInt8) throws -> Data? {
        let fd = try endpoint(false)
        if fd < 0 {
            guard try idle() else { throw Failure("Agent unreachable. Revocation unconfirmed.") }
            return nil
        }
        defer { close(fd) }
        try secure(fd)
        try Peer.authorize(fd, command: command)
        var byte = command
        guard send(fd, &byte, 1, 0) == 1 else { throw Failure("Session unavailable.") }
        var data = Data()
        var bytes = [UInt8](repeating: 0, count: 4096)
        while data.count < 65536 {
            let n = recv(fd, &bytes, bytes.count, 0)
            if n == 0 && !data.isEmpty { return data }
            guard n > 0 else { break }
            data.append(contentsOf: bytes.prefix(n))
        }
        throw Failure("Session ended or timed out.")
    }

    static let get: UInt8 = 1, status: UInt8 = 2, lock: UInt8 = 3

    func start(seconds: Int, keep: Bool) throws {
        let worker = Process()
        let ready = Pipe()
        worker.executableURL = Bundle.main.executableURL
        worker.arguments = ["_serve", name, String(seconds), keep ? "keep" : "lock"]
        worker.standardInput = FileHandle.nullDevice
        worker.standardOutput = ready
        worker.standardError = FileHandle.standardError
        worker.environment = ["HOME": try Runtime.home(), "PATH": "/usr/bin:/bin"]
        try worker.run()
        let result = ready.fileHandleForReading.readDataToEndOfFile()
        guard result == Data("ready".utf8) else {
            throw Failure("Session did not start.")
        }
    }

    func stop() throws -> Bool {
        guard let reply = try request(Self.lock) else { return false }
        guard reply == Data("locked".utf8), try idle() else {
            throw Failure("Could not verify revocation for \(name).")
        }
        return true
    }

    func serve(seconds: Int, keep: Bool) throws {
        var mutex: Int32 = -1
        var fd: Int32 = -1
        let lifetime = try Lifetime(keep: keep)
        defer {
            if fd >= 0 { close(fd); unlink(path) }
            if mutex >= 0 { close(mutex) }
        }
        let payload: Data = try Runtime.exclusive {
            try Policy.read(name).validate(seconds, keep: keep)
            guard lifetime.active() else { throw Failure("An active macOS desktop session is required.") }
            mutex = open(path + ".lock", O_CREAT | O_RDWR | O_NOFOLLOW | O_CLOEXEC, 0o600)
            guard mutex >= 0, flock(mutex, LOCK_EX | LOCK_NB) == 0 else {
                throw Failure("Session already running. Lock it first.")
            }
            unlink(path)
            fd = try endpoint(true)
            let reason = "Unlock \(name) for \(duration(seconds))" +
                (keep ? ", including during screen lock, sleep and user switching" : ", until screen lock or sleep")
            let credential = try unlockCredential(name, reason)
            guard lifetime.active(), listen(fd, 8) == 0 else { throw Failure("Unable to start session.") }
            return try JSONEncoder().encode(credential)
        }
        let deadline = ContinuousClock.now + .seconds(seconds)
        try FileHandle.standardOutput.write(contentsOf: Data("ready".utf8))
        dup2(STDIN_FILENO, STDERR_FILENO)
        dup2(STDIN_FILENO, STDOUT_FILENO)
        var event = pollfd(fd: fd, events: Int16(POLLIN), revents: 0)
        while ContinuousClock.now < deadline {
            _ = RunLoop.main.run(mode: .default, before: Date())
            guard lifetime.active() else { return }
            let result = poll(&event, 1, 250)
            if result < 0 && errno != EINTR { return }
            guard result > 0 else { continue }
            let client = accept(fd, nil, nil)
            if client < 0 { continue }
            defer { close(client) }
            do {
                try secure(client)
                var command: UInt8 = 0
                guard recv(client, &command, 1, 0) == 1 else { continue }
                try Peer.authorize(client, command: command)
                guard ContinuousClock.now < deadline, lifetime.active() else { return }
                let response: Data
                switch command {
                case Self.get:
                    try Policy.read(name).validate(seconds, keep: keep)
                    response = payload
                case Self.lock:
                    // No further reads. Release the lifetime lock before acknowledging.
                    close(fd)
                    unlink(path)
                    close(mutex)
                    let reply = Data("locked".utf8)
                    _ = reply.withUnsafeBytes { send(client, $0.baseAddress, $0.count, 0) }
                    _exit(0)
                case Self.status:
                    let left = ContinuousClock.now.duration(to: deadline).components.seconds
                    let mode = keep ? "kept" : "revoked"
                    response = Data("unlocked (\(left)s remaining, \(mode) on screen lock)".utf8)
                default: continue
                }
                guard ContinuousClock.now < deadline else { return }
                try FileHandle(fileDescriptor: client, closeOnDealloc: false).write(contentsOf: response)
            } catch { continue }
        }
    }
}
