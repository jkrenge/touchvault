func unlockPair(_ name: String) throws -> Pair {
    try Vault.load(name).open(for: name)
}
