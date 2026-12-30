import Foundation

enum Mapping: Codable, Equatable {
    case pair(key: String, secret: String)
    case token(name: String)

    static func defaults(_ profile: String) -> Mapping {
        let key = profile.uppercased() + "_ACCESS_KEY"
        return .pair(key: key, secret: key + "_SECRET")
    }

    static func parse(_ profile: String, _ options: ArraySlice<String>) throws -> Mapping {
        var args = options
        var fields: [String: String] = [:]
        while let flag = args.popFirst() {
            guard ["--key-env", "--secret-env", "--token-env"].contains(flag),
                  fields[flag] == nil, let value = args.popFirst() else {
                throw Failure("Expected unique --key-env NAME, --secret-env NAME or --token-env NAME options.")
            }
            fields[flag] = value
        }
        let mapping: Mapping
        if let token = fields["--token-env"] {
            guard fields.count == 1 else { throw Failure("Use --token-env alone.") }
            mapping = .token(name: token)
        } else {
            let key = profile.uppercased() + "_ACCESS_KEY"
            mapping = .pair(key: fields["--key-env"] ?? key,
                            secret: fields["--secret-env"] ?? key + "_SECRET")
        }
        try mapping.validate()
        return mapping
    }

    var names: [String] {
        switch self {
        case let .pair(key, secret): return [key, secret]
        case let .token(name): return [name]
        }
    }

    func validate() throws {
        let reserved: Set<String> = [
            "TOUCHVAULT_FD", "PATH", "HOME", "SHELL", "ENV", "BASH_ENV", "ZDOTDIR",
            "IFS", "PWD", "TMPDIR", "USER", "LOGNAME", "NODE_OPTIONS", "PYTHONPATH",
            "PYTHONHOME", "RUBYOPT", "PERL5OPT", "LD_PRELOAD", "LD_LIBRARY_PATH",
            "DYLD_INSERT_LIBRARIES", "DYLD_LIBRARY_PATH", "DYLD_FRAMEWORK_PATH"
        ]
        guard Set(names).count == names.count else { throw Failure("Use distinct environment names.") }
        for name in names {
            guard name.range(of: "^[A-Za-z_][A-Za-z0-9_]{0,254}\\z", options: .regularExpression) != nil,
                  !reserved.contains(name) else { throw Failure("Invalid or reserved environment name.") }
        }
    }

    // Bind the routing metadata to the ciphertext. Names cannot contain NUL.
    var associatedData: Data {
        Data((["touchvault-v2"] + names).joined(separator: "\0").utf8)
    }

    func describe(_ profile: String, unlocked: Bool) -> String {
        let fields: String
        switch self {
        case let .pair(key, secret): fields = "Access key:  \(key)\nSecret:      \(secret)"
        case let .token(name): fields = "Token:       \(name)"
        }
        return "Profile:     \(profile)\n\(fields)\nStatus:      \(unlocked ? "Unlocked" : "Locked")"
    }
}

// This is also the file descriptor wire format. Preserve the original key/secret JSON.
struct Values: Codable, Equatable {
    let key: String?
    let secret: String?
    let token: String?

    init(key: String, secret: String) {
        self.key = key
        self.secret = secret
        token = nil
    }

    init(token: String) {
        self.token = token
        key = nil
        secret = nil
    }
}

struct Credential: Codable, Equatable {
    let mapping: Mapping
    let values: Values

    func bindings() throws -> [(String, String)] {
        try mapping.validate()
        let fields: [(String, String)]
        switch (mapping, values.key, values.secret, values.token) {
        case let (.pair(keyName, secretName), key?, secret?, nil):
            fields = [(keyName, key), (secretName, secret)]
        case let (.token(name), nil, nil, token?):
            fields = [(name, token)]
        default: throw Failure("Credential fields do not match the profile.")
        }
        guard fields.allSatisfy({ !$0.1.isEmpty && $0.1.utf8.count < 4095 && !$0.1.utf8.contains(0) })
        else { throw Failure("Invalid credential data.") }
        return fields
    }
}
