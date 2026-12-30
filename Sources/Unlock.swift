func unlockPair(_ name: String, _ reason: String) throws -> Pair {
    try Vault.load(name).open(for: name, reason: reason)
}
