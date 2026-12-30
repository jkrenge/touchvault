import Foundation

@main
struct KeychainTest {
    static func main() throws {
        let name = "test_" + UUID().uuidString.lowercased().replacingOccurrences(of: "-", with: "").prefix(24)
        let pair = Credential(mapping: .defaults(name), values: Values(key: "fake-access-key", secret: "fake-secret"))
        try Vault.add(name, pair)
        defer { try? Vault.remove(name) }
        let envelope = try Vault.load(name)
        let encoded = try JSONEncoder().encode(envelope)
        guard envelope.version == 1, envelope.mapping == nil, encoded.range(of: Data("fake-secret".utf8)) == nil else { throw Failure("Plaintext found") }
        var legacy = try JSONSerialization.jsonObject(with: encoded) as! [String: Any]
        legacy.removeValue(forKey: "version")
        let legacyData = try JSONSerialization.data(withJSONObject: legacy)
        let entry = try JSONDecoder().decode(Envelope.self, from: legacyData)
        guard entry.version == nil, entry.deviceKey == envelope.deviceKey,
              entry.ciphertext == envelope.ciphertext else { throw Failure("Migration failed") }
        legacy["version"] = 999
        let invalid = try JSONDecoder().decode(Envelope.self, from: JSONSerialization.data(withJSONObject: legacy))
        do {
            _ = try invalid.open(for: name)
            throw Failure("Accepted unknown version")
        } catch let error as Failure where error.description.contains("Unsupported") {}
        if CommandLine.arguments.contains("--interactive") {
            let got = try entry.open(for: name)
            guard got == pair else { throw Failure("Mismatch") }
            print("Legacy format Touch ID decryption passed")
        }
        let examples = [
            Credential(mapping: .token(name: "DEMO_TOKEN"), values: Values(token: "dummy-value")),
            Credential(mapping: .pair(key: "CLIENT_ID", secret: "CLIENT_SECRET"),
                       values: Values(key: "dummy-id", secret: "dummy-value"))
        ]
        for (index, credential) in examples.enumerated() {
            let profile = name + String(index)
            try Vault.add(profile, credential)
            defer { try? Vault.remove(profile) }
            let item = try Vault.load(profile)
            let mapping = try item.metadata(for: profile)
            let json = try JSONEncoder().encode(item)
            guard item.version == 2, mapping == credential.mapping,
                  json.range(of: Data("dummy-value".utf8)) == nil,
                  json.range(of: Data("dummy-id".utf8)) == nil
            else { throw Failure("Invalid extended profile") }
            if CommandLine.arguments.contains("--interactive") {
                guard try item.open(for: profile) == credential else { throw Failure("Decryption mismatch") }
            }
        }
        print("Keychain storage and format tests passed")
    }
}
