import Foundation

@main
struct KeychainTest {
    static func main() throws {
        let name = "test_" + UUID().uuidString.lowercased()
        let pair = Pair(key: "fake-access-key", secret: "fake-secret")
        try Vault.add(name, pair)
        defer { try? Vault.remove(name) }
        let envelope = try Vault.load(name)
        let encoded = try JSONEncoder().encode(envelope)
        guard encoded.range(of: Data(pair.secret.utf8)) == nil else { throw Failure("Plaintext found") }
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
            guard got.key == pair.key && got.secret == pair.secret else { throw Failure("Mismatch") }
            print("Legacy format Touch ID decryption passed")
        }
        print("Keychain storage and format tests passed")
    }
}
