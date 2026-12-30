import Foundation

@main
struct Boundaries {
    static func main() throws {
        guard try Runtime.home() != "/nonexistent" else { throw Failure("Trusted HOME environment") }
        try Peer.requireSession(100, local: 100)
        do {
            try Peer.requireSession(101, local: 100)
            throw Failure("Accepted a foreign audit session")
        } catch let error as Failure where error.description.contains("another login session") {}
        precondition(!Lifetime.slept(elapsed: .seconds(20), running: .seconds(20)))
        precondition(!Lifetime.slept(elapsed: .milliseconds(1020), running: .seconds(1)))
        precondition(Lifetime.slept(elapsed: .seconds(60), running: .seconds(10)))
        func parse(_ args: [String]) throws -> Mapping { try Mapping.parse("demo", args[...]) }
        guard try parse([]) == .defaults("demo"),
              try parse(["--secret-env", "ApiSecret"]) == .pair(key: "DEMO_ACCESS_KEY", secret: "ApiSecret"),
              try parse(["--key-env", "ID"]) == .pair(key: "ID", secret: "DEMO_ACCESS_KEY_SECRET"),
              try parse(["--secret-env", "S", "--key-env", "K"]) == .pair(key: "K", secret: "S"),
              try parse(["--token-env", "MY_TOKEN"]) == .token(name: "MY_TOKEN")
        else { throw Failure("Unexpected environment mapping") }
        for args in [["--unknown", "A"], ["--token-env"], ["--key-env", "1INVALID"],
                     ["--key-env", "A=B"], ["--token-env", "A-B"], ["--token-env", ""],
                     ["--token-env", "PATH"], ["--secret-env", "TOUCHVAULT_FD"],
                     ["--key-env", "A", "--secret-env", "A"], ["--token-env", "A", "--key-env", "K"],
                     ["--key-env", "A", "--key-env", "B"], ["--token-env", "A", "--token-env", "B"]] {
            precondition((try? parse(args)) == nil)
        }
        let mixed = Credential(mapping: .token(name: "T"), values: Values(key: "a", secret: "b"))
        precondition((try? mixed.bindings()) == nil)
        print("Environment mapping tests passed")
        print("Account home, audit-session comparison and sleep clock checks passed")
    }
}
