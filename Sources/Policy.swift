import Foundation
import Darwin

let version = "1.2.0"

func ttl(_ value: String) throws -> Int {
    guard let unit = value.last, let multiplier = ["s": 1, "m": 60, "h": 3600][String(unit)],
          let amount = Int(value.dropLast()), amount > 0, amount <= 86400 / multiplier
    else { throw Failure("TTL must be between 1s and 24h.") }
    return amount * multiplier
}

func duration(_ seconds: Int) -> String {
    if seconds % 3600 == 0 { return "\(seconds / 3600)h" }
    if seconds % 60 == 0 { return "\(seconds / 60)m" }
    return "\(seconds)s"
}

struct Policy {
    var defaultTTL = 3600
    var maximum = 86400
    var onceOnly = false
    var allowKeep = true
    var requireFD = false

    static func read(_ name: String) throws -> Policy {
        #if FIXTURE
        let path = Runtime.root + "/policies.json"
        #else
        let path = try Runtime.home() + "/.config/touchvault/policies.json"
        #endif
        let fd = open(path, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)
        if fd < 0 && errno == ENOENT { return Policy() }
        guard fd >= 0 else { throw Failure("Cannot open policies.json.") }
        defer { close(fd) }
        var info = stat()
        guard fstat(fd, &info) == 0, info.st_mode & S_IFMT == S_IFREG,
              info.st_uid == getuid(), info.st_mode & 0o022 == 0, info.st_size <= 65536
        else { throw Failure("Unsafe policy file. Use a user-owned regular file with mode 600.") }
        let file = FileHandle(fileDescriptor: fd, closeOnDealloc: false)
        let data = try file.readToEnd() ?? Data()
        struct Settings: Decodable {
            let defaultTTL, maxTTL: String?
            let onceOnly, allowKeep, requireFD: Bool?
        }
        let keys = Set(["defaultTTL","maxTTL","onceOnly","allowKeep","requireFD"])
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String:[String:Any]],
              object.allSatisfy({ Runtime.valid($0.key) && keys.isSuperset(of: $0.value.keys)
                  && !$0.value.values.contains(where: { $0 is NSNull }) }),
              let settings = try? JSONDecoder().decode([String:Settings].self, from: data)
        else { throw Failure("Invalid policies.json. Check names, keys and value types.") }
        guard let item = settings[name] else { return Policy() }
        let maxTTL = try ttl(item.maxTTL ?? "24h")
        let initial = try item.defaultTTL.map(ttl) ?? min(3600, maxTTL)
        guard initial <= maxTTL else { throw Failure("defaultTTL exceeds maxTTL.") }
        return Policy(defaultTTL: initial, maximum: maxTTL, onceOnly: item.onceOnly ?? false,
                      allowKeep: item.allowKeep ?? true, requireFD: item.requireFD ?? false)
    }

    func validate(_ seconds: Int, keep: Bool) throws {
        guard !onceOnly else { throw Failure("This profile requires run --once.") }
        guard seconds > 0 && seconds <= maximum else { throw Failure("Maximum TTL is \(duration(maximum)).") }
        guard !keep || allowKeep else { throw Failure("Profile must lock with the screen.") }
    }
}

enum Runtime {
    static func home() throws -> String {
        guard let directory = getpwuid(getuid())?.pointee.pw_dir,
              let path = String(validatingCString: directory), path.hasPrefix("/") else {
            throw Failure("Cannot determine the account home directory.")
        }
        return path
    }

    static func valid(_ value: String) -> Bool {
        value.range(of: "^[a-z][a-z0-9_]{0,31}\\z", options: .regularExpression) != nil
    }

    static let root: String = {
        var buffer = [CChar](repeating: 0, count: Int(PATH_MAX))
        let len = confstr(_CS_DARWIN_USER_TEMP_DIR, &buffer, buffer.count)
        guard len > 1, len <= buffer.count else { return "" }
        #if LIVE_DESKTOP && FIXTURE
        return String(cString: buffer) + "tv-desktop"
        #elseif FIXTURE
        return String(cString: buffer) + "tv-tests"
        #else
        return String(cString: buffer) + "tv1"
        #endif
    }()

    static func prepare() throws {
        var info = stat()
        guard !root.isEmpty, mkdir(root, 0o700) == 0 || errno == EEXIST,
              lstat(root, &info) == 0, info.st_uid == getuid(),
              info.st_mode & S_IFMT == S_IFDIR, info.st_mode & 0o077 == 0
        else { throw Failure("Unsafe socket directory.") }
    }

    // Serialize credential mutations and agent startup across login sessions.
    static func exclusive<T>(_ body: () throws -> T) throws -> T {
        let file = open(root + "/.gate", O_CREAT | O_RDWR | O_NOFOLLOW | O_CLOEXEC, 0o600)
        guard file >= 0 else { throw Failure("Cannot access session gate.") }
        defer { close(file) }
        guard flock(file, LOCK_EX | LOCK_NB) == 0 else {
            throw Failure("Credential operation in progress. Retry after it completes.")
        }
        return try body()
    }

    static func profiles() throws -> [String] {
        let names = try FileManager.default.contentsOfDirectory(atPath: root).map {
            $0.hasSuffix(".lock") ? String($0.dropLast(5)) : $0
        }
        return Set(names.filter(valid)).sorted()
    }
}
