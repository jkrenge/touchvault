import Darwin
import Foundation

enum Skill {
    static let usage = """
    touchvault skill
    touchvault skill install codex|claude [--project]
    touchvault skill install codex claude [--project]

    Print the bundled SKILL.md or install it for the selected agents.
    By default installation is user-wide. --project uses the current directory.
    Existing files with different content are preserved.
    """

    static let markdown = """
    ---
    name: touchvault
    description: Use the TouchVault macOS CLI to run an authorized command with a stored API token or key pair, check variable mappings, or troubleshoot TouchVault access without revealing credentials.
    ---

    # TouchVault

    Use the profile the user selected for the requested task. If unclear, ask for the profile name only. Never ask for a token, key or secret in chat. A stored or unlocked credential does not authorize additional actions.

    1. Run `touchvault describe PROFILE` to check variable names and lock status. Compare the names with the receiving tool's documented inputs or source. Do not guess them from the profile name.
    2. If the profile is missing or mismatched, explain the expected names. Have the user enter values at the hidden prompts in their own terminal. Use `touchvault add PROFILE --token-env TOKEN_NAME` for one token or `touchvault add PROFILE --key-env KEY_NAME --secret-env SECRET_NAME` for a pair. Do not remove an existing profile to change its mapping.
    3. Check the executable, arguments, script and destination before passing credentials. Explain what the Touch ID prompt will approve. For a locked profile prefer `touchvault run PROFILE --once -- COMMAND ARG...`. For an already unlocked profile use `touchvault run PROFILE -- COMMAND ARG...` only when the user intends to use that session. If one-time approval is required, ask before locking a shared session.
    4. Prefer `--delivery fd` before the separator when the receiving program supports it. The program reads JSON from the descriptor numbered by `TOUCHVAULT_FD` and closes it promptly. The fields are `token` or `key` and `secret`. Otherwise use the mapped environment variables directly in the trusted program.

    Never print credentials, read them into the conversation, dump the environment, or put values in arguments, logs or files. Avoid shell tracing and verbose request logs. Verify success using exit status and non-sensitive output. If approval is cancelled or a policy blocks access, stop and explain. Do not retry biometric prompts, weaken policy or start a cached session without permission.
    """ + "\n"

    static func run(_ args: ArraySlice<String>) throws {
        if args.isEmpty {
            print(markdown, terminator: "")
            return
        }
        if args.elementsEqual(["--help"]) { print(usage); return }
        let project = args.last == "--project"
        let targets = args.dropFirst().dropLast(project ? 1 : 0)
        guard args.first == "install", !targets.isEmpty,
              targets.allSatisfy({ $0 == "codex" || $0 == "claude" }),
              targets.count == Set(targets).count else { throw Failure(usage) }
        let root = project ? FileManager.default.currentDirectoryPath : try Runtime.home()
        for target in targets {
            let directory = target == "codex" ? ".agents" : ".claude"
            try install(root: root, directory: directory)
        }
    }

    // Operate relative to opened directories. Never follow a project's symlinks
    // or truncate a user-maintained skill.
    private static func install(root: String, directory: String) throws {
        let flags = O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC
        var parent = open(root, flags)
        guard parent >= 0 else { throw Failure("Cannot open installation root.") }
        defer { close(parent) }
        for part in [directory, "skills", "touchvault"] {
            guard mkdirat(parent, part, 0o755) == 0 || errno == EEXIST else {
                throw Failure("Cannot create skill directory.")
            }
            let next = openat(parent, part, flags)
            guard next >= 0 else { throw Failure("Expected a real directory for \(part).") }
            close(parent)
            parent = next
        }
        let path = root + "/" + directory + "/skills/touchvault/SKILL.md"
        let data = Data(markdown.utf8)
        let fd = openat(parent, "SKILL.md", O_WRONLY | O_CREAT | O_EXCL | O_CLOEXEC, 0o644)
        if fd < 0 {
            guard errno == EEXIST else { throw Failure("Cannot create \(path).") }
            let existing = openat(parent, "SKILL.md", O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)
            guard existing >= 0 else { throw Failure("Cannot safely read \(path).") }
            defer { close(existing) }
            var info = stat()
            guard fstat(existing, &info) == 0, info.st_mode & S_IFMT == S_IFREG,
                  info.st_size == data.count,
                  try FileHandle(fileDescriptor: existing, closeOnDealloc: false).read(upToCount: data.count) == data
            else { throw Failure("Existing skill differs at \(path). Review it before replacing it.") }
            print("Already installed \(path)")
            return
        }
        defer { close(fd) }
        try FileHandle(fileDescriptor: fd, closeOnDealloc: false).write(contentsOf: data)
        print("Installed \(path)")
    }
}
