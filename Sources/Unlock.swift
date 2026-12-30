func profileMapping(_ name: String) throws -> Mapping {
    try Vault.load(name).metadata(for: name)
}

func unlockCredential(_ name: String, _ reason: String) throws -> Credential {
    try Vault.load(name).open(for: name, reason: reason)
}
