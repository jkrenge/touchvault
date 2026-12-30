import AppKit
import Darwin
import Foundation
import Security

// One process per unlocked profile. The public socket never accepts credentials.
struct Agent {
    let path: String
    let name: String

    init(_ profile: String) throws {
        guard profile.range(of: "^[a-z][a-z0-9_]{0,31}\\z", options: .regularExpression) != nil
        else { throw Failure("Use a lowercase profile name, e.g. gong.") }
        name = profile
        var session: SecuritySessionId = 0
        guard SessionGetInfo(callerSecuritySession, &session, nil) == 0 else {
            throw Failure("Cannot identify login session.")
        }
        let dir = "/private/tmp/touchvault-\(getuid())-\(session)"
        var info = stat()
        guard mkdir(dir, 0o700) == 0 || errno == EEXIST,
              lstat(dir, &info) == 0, info.st_uid == getuid(),
              info.st_mode & S_IFMT == S_IFDIR, info.st_mode & 0o077 == 0
        else { throw Failure("Unsafe socket directory.") }
        path = dir + "/" + profile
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

    func request(_ command: UInt8) throws -> Data? {
        let fd = try endpoint(false)
        if fd < 0 {
            let mutex = open(path + ".lock", O_RDONLY | O_NOFOLLOW)
            if mutex >= 0 {
                defer { close(mutex) }
                guard flock(mutex, LOCK_SH | LOCK_NB) == 0 else {
                    throw Failure("Unlock in progress. Cancel Touch ID or retry after unlock.")
                }
            }
            return nil
        }
        defer { close(fd) }
        try secure(fd)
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

    func start(seconds: Int) throws {
        let worker = Process()
        let ready = Pipe()
        worker.executableURL = Bundle.main.executableURL
        worker.arguments = ["_serve", name, String(seconds)]
        worker.standardInput = FileHandle.nullDevice
        worker.standardOutput = ready
        worker.standardError = FileHandle.standardError
        worker.environment = ["HOME": NSHomeDirectory(), "PATH": "/usr/bin:/bin"]
        try worker.run()
        let result = ready.fileHandleForReading.readDataToEndOfFile()
        guard result == Data("ready".utf8) else {
            throw Failure("Session did not start.")
        }
    }

    func serve(seconds: Int, loadPair: (String) throws -> Pair) throws {
        let mutex = open(path + ".lock", O_CREAT | O_RDWR | O_NOFOLLOW, 0o600)
        guard mutex >= 0, flock(mutex, LOCK_EX | LOCK_NB) == 0 else {
            throw Failure("Session already running. Lock it before unlocking again.")
        }
        defer { close(mutex) }
        unlink(path)
        let fd = try endpoint(true)
        defer { close(fd); unlink(path) }
        let pair = try loadPair(name)
        let deadline = ContinuousClock.now + .seconds(seconds)
        let payload = try JSONEncoder().encode(pair)
        guard listen(fd, 8) == 0 else { throw Failure("Unable to start session.") }
        _ = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.willPowerOffNotification, object: nil, queue: nil
        ) { _ in _exit(0) }
        FileHandle.standardOutput.write(Data("ready".utf8))
        dup2(STDIN_FILENO, STDERR_FILENO)
        dup2(STDIN_FILENO, STDOUT_FILENO)
        var event = pollfd(fd: fd, events: Int16(POLLIN), revents: 0)
        while ContinuousClock.now < deadline {
            _ = RunLoop.main.run(mode: .default, before: Date())
            let remaining = ContinuousClock.now.duration(to: deadline).components.seconds
            let result = poll(&event, 1, remaining > 0 ? 1000 : 50)
            if result < 0 && errno != EINTR { return }
            guard result > 0 else { continue }
            let client = accept(fd, nil, nil)
            if client < 0 { continue }
            defer { close(client) }
            do { try secure(client) } catch { continue }
            var command: UInt8 = 0
            guard recv(client, &command, 1, 0) == 1, ContinuousClock.now < deadline else { continue }
            let response: Data
            switch command {
            case Self.get: response = payload
            case Self.lock: response = Data("locked".utf8)
            case Self.status:
                let left = ContinuousClock.now.duration(to: deadline).components.seconds
                response = Data("unlocked (\(left)s remaining)".utf8)
            default: continue
            }
            _ = response.withUnsafeBytes { send(client, $0.baseAddress, $0.count, 0) }
            if command == Self.lock {
                unlink(path)
                close(client)
                _exit(0)
            }
        }
    }
}
