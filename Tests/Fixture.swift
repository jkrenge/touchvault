// Linked only into the session test executable in place of Sources/Unlock.swift.
func unlockPair(_ name: String) throws -> Pair {
    Pair(key: "sample-key", secret: "sample-secret")
}
