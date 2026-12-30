// Linked only into the test executable in place of Sources/Unlock.swift.
import Foundation

func profileMapping(_ name: String) throws -> Mapping {
    if name.hasSuffix("_token") { return .token(name: "DEMO_TOKEN") }
    if name.hasSuffix("_custom") { return .pair(key: "CLIENT_ID", secret: "CLIENT_SECRET") }
    return .defaults(name)
}

func unlockCredential(_ name: String, _ reason: String) throws -> Credential {
    let hold = Runtime.root + "/.hold"
    if name.hasSuffix("_pending") {
        try reason.write(toFile: hold + ".ready", atomically: true, encoding: .utf8)
        let timeout = ContinuousClock.now + .seconds(20)
        while FileManager.default.fileExists(atPath: hold) {
            guard ContinuousClock.now < timeout else { throw Failure("Fixture timeout") }
            Thread.sleep(forTimeInterval: 0.05)
        }
    }
    let mapping = try profileMapping(name)
    if case .token = mapping {
        return Credential(mapping: mapping, values: Values(token: "sample-token"))
    }
    if name.hasSuffix("_large") {
        // Six JSON bytes per input byte, near the worst case for the socket.
        let value = String(repeating: "\u{1}", count: 4094)
        return Credential(mapping: mapping, values: Values(key: value, secret: value))
    }
    return Credential(mapping: mapping, values: Values(key: "sample-key", secret: "sample-secret"))
}
