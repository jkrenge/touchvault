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
        if CommandLine.arguments.contains("--interactive") {
            let got = try envelope.open(for: name)
            guard got.key == pair.key && got.secret == pair.secret else { throw Failure("Mismatch") }
            print("Touch ID decryption passed")
        }
        print("Keychain storage passed")
    }
}
