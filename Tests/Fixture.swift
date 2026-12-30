// Linked only into the test executable in place of Sources/Unlock.swift.
import Foundation

func unlockPair(_ name: String, _ reason: String) throws -> Pair {
    let hold = Runtime.root + "/.hold"
    if name.hasSuffix("_pending") {
        try reason.write(toFile: hold + ".ready", atomically: true, encoding: .utf8)
        let timeout = ContinuousClock.now + .seconds(20)
        while FileManager.default.fileExists(atPath: hold) {
            guard ContinuousClock.now < timeout else { throw Failure("Fixture timeout") }
            Thread.sleep(forTimeInterval: 0.05)
        }
    }
    if name.hasSuffix("_large") {
        // Six JSON bytes per input byte, near the worst case for the socket.
        let value = String(repeating: "\u{1}", count: 4094)
        return Pair(key: value, secret: value)
    }
    return Pair(key: "sample-key", secret: "sample-secret")
}
