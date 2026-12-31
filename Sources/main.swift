import Foundation
import Darwin

let usage = """
TouchVault \(version)
touchvault add PROFILE [--key-env NAME] [--secret-env NAME]
touchvault add PROFILE --token-env NAME
touchvault describe PROFILE
touchvault unlock PROFILE [--ttl 1h] [--keep-on-screen-lock]
touchvault status [PROFILE]
touchvault run PROFILE [--once] [--delivery env|fd] -- COMMAND [ARG ...]
touchvault lock PROFILE | --all
touchvault remove PROFILE
touchvault skill [install codex|claude [--project]]
touchvault --version
"""

func hidden(_ prompt: String) throws -> String {
    var buffer = [CChar](repeating: 0, count: 4096)
    defer { _ = buffer.withUnsafeMutableBytes { memset_s($0.baseAddress, $0.count, 0, $0.count) } }
    let count = buffer.count
    guard readpassphrase(prompt, &buffer, count, RPP_REQUIRE_TTY) != nil,
          let value = String(validatingCString: buffer), !value.isEmpty, value.utf8.count < count - 1
    else { throw Failure("Enter a nonempty value up to 4094 bytes in a terminal.") }
    return value
}

func execute(_ command: [String], credential: Credential, useFD: Bool) throws {
    let fields = try credential.bindings()
    unsetenv("TOUCHVAULT_FD")
    if useFD {
        for (name, _) in fields { unsetenv(name) }
        var sockets: [Int32] = [-1, -1]
        guard socketpair(AF_UNIX, SOCK_STREAM, 0, &sockets) == 0 else { throw Failure("Cannot create delivery channel.") }
        defer { close(sockets[1]) }
        let fd = fcntl(sockets[0], F_DUPFD, 3)
        close(sockets[0])
        let data = try JSONEncoder().encode(credential.values)
        // The child cannot drain the socket until exec. Queue even a fully
        // JSON-escaped pair in one nonblocking write or fail before exec.
        var capacity: Int32 = 65536
        let size = socklen_t(MemoryLayout.size(ofValue: capacity))
        guard fd >= 3, data.count <= capacity,
              setsockopt(fd, SOL_SOCKET, SO_RCVBUF, &capacity, size) == 0,
              setsockopt(sockets[1], SOL_SOCKET, SO_SNDBUF, &capacity, size) == 0,
              data.withUnsafeBytes({ send(sockets[1], $0.baseAddress, $0.count, MSG_DONTWAIT) }) == data.count,
              setenv("TOUCHVAULT_FD", String(fd), 1) == 0 else { throw Failure("Cannot deliver credential descriptor.") }
    } else {
        for (name, value) in fields {
            guard setenv(name, value, 1) == 0 else { throw Failure("Cannot deliver credential environment.") }
        }
    }
    signal(SIGPIPE, SIG_DFL)
    var argv = command.map { strdup($0) } + [nil]
    guard argv.dropLast().allSatisfy({ $0 != nil }) else { throw Failure("Cannot allocate command.") }
    execvp(command[0], &argv)
    throw Failure("Failed to execute command (errno \(errno)).")
}

func run(_ agent: Agent, _ options: [String]) throws {
    guard let separator = options.firstIndex(of: "--"), separator + 1 < options.count else { throw Failure(usage) }
    var flags = options.prefix(separator)
    let command = Array(options.dropFirst(separator + 1))
    var once = false
    var delivery: String?
    while let flag = flags.popFirst() {
        switch flag {
        case "--once" where !once: once = true
        case "--delivery" where delivery == nil:
            guard let mode = flags.popFirst(), ["env","fd"].contains(mode) else { throw Failure(usage) }
            delivery = mode
        default: throw Failure(usage)
        }
    }
    let name = agent.name
    let policy = try Policy.read(name)
    guard !policy.requireFD || delivery == "fd" else { throw Failure("Profile requires --delivery fd.") }
    guard !policy.onceOnly || once else { throw Failure("Profile requires --once.") }
    let credential: Credential
    if once {
        credential = try Runtime.exclusive {
            guard try agent.idle() else { throw Failure("Lock the cached session before using --once.") }
            let lifetime = try Lifetime(keep: false)
            guard lifetime.active() else { throw Failure("Active desktop required.") }
            let executable = (command[0] as NSString).lastPathComponent
            guard !executable.isEmpty, executable.count <= 120,
                  executable.unicodeScalars.allSatisfy({ !CharacterSet.controlCharacters.contains($0) })
            else { throw Failure("Invalid executable name for Touch ID prompt.") }
            let credential = try unlockCredential(name, "Use \(name) once with \(executable) without caching")
            guard lifetime.active() else { throw Failure("Desktop no longer active.") }
            return credential
        }
    } else {
        guard let data = try agent.request(Agent.get) else {
            throw Failure("Locked. Run touchvault unlock \(name).")
        }
        credential = try JSONDecoder().decode(Credential.self, from: data)
    }
    try execute(command, credential: credential, useFD: delivery == "fd")
}

func main(_ args: [String]) throws {
    if args.isEmpty || args == ["--help"] || args == ["help"] { print(usage); return }
    if args == ["--version"] { print("touchvault \(version)"); return }
    if args.first == "skill" { try Skill.run(args.dropFirst()); return }
    try Runtime.prepare()
    if args == ["lock","--all"] || args == ["status"] {
        // A prompt for another profile must never block revocation.
        var failures = 0, count = 0
        for name in try Runtime.profiles() {
            do {
                let agent = try Agent(name)
                if args[0] == "lock" {
                    if try agent.stop() { count += 1 }
                } else if let data = try agent.request(Agent.status) {
                    print(name, String(decoding: data, as: UTF8.self))
                    count += 1
                }
            } catch { failures += 1; print(name, "unconfirmed") }
        }
        guard failures == 0 else { throw Failure("Could not verify every session.") }
        if count == 0 { print("No active sessions.") }
        else if args[0] == "lock" { print("Locked \(count) session(s).") }
        return
    }
    guard args.count >= 2 else { throw Failure(usage) }
    let agent = try Agent(args[1])
    let name = agent.name
    switch args[0] {
    case "describe" where args.count == 2:
        let mapping = try profileMapping(name)
        print(try mapping.describe(name, unlocked: agent.request(Agent.status) != nil))
    case "add":
        let mapping = try Mapping.parse(name, args.dropFirst(2))
        let values: Values
        switch mapping {
        case .pair:
            values = try Values(key: hidden("Access key: "), secret: hidden("Access key secret: "))
        case .token:
            values = try Values(token: hidden("Token: "))
        }
        try Runtime.exclusive {
            guard try agent.idle() else { throw Failure("Lock this profile first.") }
            try Vault.add(name, Credential(mapping: mapping, values: values))
        }
        print("Stored \(name) in Keychain. Locked.")
    case "unlock":
        let policy = try Policy.read(name)
        var flags = args.dropFirst(2)
        var requested: Int?
        var keep = false
        while let flag = flags.popFirst() {
            switch flag {
            case "--ttl" where requested == nil:
                guard let value = flags.popFirst() else { throw Failure(usage) }
                requested = try ttl(value)
            case "--keep-on-screen-lock" where !keep: keep = true
            default: throw Failure(usage)
            }
        }
        let seconds = requested ?? policy.defaultTTL
        try policy.validate(seconds, keep: keep)
        try agent.start(seconds: seconds, keep: keep)
        print("Unlocked \(name) for \(duration(seconds))" + (keep ? ", including during screen lock." : " or until screen lock or sleep."))
    case "_serve" where args.count == 4 && ["keep","lock"].contains(args[3]):
        try agent.serve(seconds: ttl(args[2] + "s"), keep: args[3] == "keep")
    case "status" where args.count == 2:
        let status = try agent.request(Agent.status)
        print(status.map { String(decoding: $0, as: UTF8.self) } ?? "locked")
    case "lock" where args.count == 2:
        print(try agent.stop() ? "Locked \(name)." : "No active session for \(name).")
    case "remove" where args.count == 2:
        guard isatty(STDIN_FILENO) == 1 else { throw Failure("Interactive confirmation required.") }
        print("Permanently delete \(name) from Keychain? Type the profile name to confirm.")
        guard readLine() == name else { throw Failure("Cancelled.") }
        _ = try agent.stop()
        try Runtime.exclusive {
            // Cover an unlock that completed between the first stop and the gate.
            _ = try agent.stop()
            try Vault.remove(name)
        }
        print("Removed \(name).")
    case "run": try run(agent, Array(args.dropFirst(2)))
    default: throw Failure(usage)
    }
}

signal(SIGPIPE, SIG_IGN)
do {
    var limit = rlimit(rlim_cur: 0, rlim_max: 0)
    guard setrlimit(RLIMIT_CORE, &limit) == 0 else { throw Failure("Cannot disable core dumps.") }
    try main(Array(CommandLine.arguments.dropFirst()))
} catch {
    let message = (error as? Failure)?.description ?? "Operation failed. Check Touch ID and Keychain access. (\((error as NSError).code))"
    FileHandle.standardError.write(Data(("touchvault: " + message + "\n").utf8))
    exit(1)
}
