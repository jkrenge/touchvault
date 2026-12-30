import Foundation
import Darwin

let usage = """
touchvault add PROFILE
touchvault unlock PROFILE [--ttl 24h]   (1s to 24h, suffix s/m/h)
touchvault status PROFILE
touchvault run PROFILE -- COMMAND [ARG ...]
touchvault lock PROFILE
touchvault remove PROFILE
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

func ttl(_ value: String) throws -> Int {
    guard let unit = value.last, let multiplier = ["s": 1, "m": 60, "h": 3600][String(unit)],
          let amount = Int(value.dropLast()), amount > 0, amount <= 86400 / multiplier
    else { throw Failure("TTL must be between 1s and 24h.") }
    return amount * multiplier
}

func execute(_ command: [String], pair: Pair, name: String) throws {
    let prefix = name.uppercased()
    guard setenv(prefix + "_ACCESS_KEY", pair.key, 1) == 0,
          setenv(prefix + "_ACCESS_KEY_SECRET", pair.secret, 1) == 0
    else { throw Failure("Unable to set credentials.") }
    signal(SIGPIPE, SIG_DFL)
    var argv = command.map { strdup($0) } + [nil]
    execvp(command[0], &argv)
    throw Failure("Failed to execute command (errno \(errno)).")
}

func main(_ args: [String]) throws {
    if args.isEmpty || args == ["--help"] || args == ["help"] { print(usage); return }
    guard args.count >= 2 else { throw Failure(usage) }
    let agent = try Agent(args[1])
    let name = agent.name
    switch args[0] {
    case "add" where args.count == 2:
        let pair = try Pair(key: hidden("Access key: "), secret: hidden("Access key secret: "))
        try Vault.add(name, pair)
        print("Stored \(name) in Keychain. Locked.")
    case "unlock" where args.count == 2 || (args.count == 4 && args[2] == "--ttl"):
        let seconds = try ttl(args.count == 2 ? "24h" : args[3])
        try agent.start(seconds: seconds)
        print("Unlocked \(name) for \(seconds)s.")
    case "_serve" where args.count == 3:
        var limit = rlimit(rlim_cur: 0, rlim_max: 0)
        guard setrlimit(RLIMIT_CORE, &limit) == 0 else { throw Failure("Cannot disable core dumps.") }
        try agent.serve(seconds: ttl(args[2] + "s"), loadPair: unlockPair)
    case "status" where args.count == 2:
        let status = try agent.request(Agent.status)
        print(status.map { String(decoding: $0, as: UTF8.self) } ?? "locked")
    case "lock" where args.count == 2:
        _ = try agent.request(Agent.lock)
        print("Locked \(name).")
    case "remove" where args.count == 2:
        guard isatty(STDIN_FILENO) == 1 else { throw Failure("Interactive confirmation required.") }
        print("Permanently delete \(name) from Keychain? Type the profile name to confirm.")
        guard readLine() == name else { throw Failure("Cancelled.") }
        _ = try agent.request(Agent.lock)
        try Vault.remove(name)
        print("Removed \(name).")
    case "run" where args.count >= 4 && args[2] == "--":
        guard let data = try agent.request(Agent.get) else {
            throw Failure("Locked. Run touchvault unlock \(name).")
        }
        try execute(Array(args.dropFirst(3)), pair: JSONDecoder().decode(Pair.self, from: data), name: name)
    default: throw Failure(usage)
    }
}

signal(SIGPIPE, SIG_IGN)
do { try main(Array(CommandLine.arguments.dropFirst())) }
catch {
    let message = (error as? Failure)?.description ?? "Operation failed. Check Touch ID and Keychain access. (\((error as NSError).code))"
    FileHandle.standardError.write(Data(("touchvault: " + message + "\n").utf8))
    exit(1)
}
