import CryptoKit
import Foundation
import LocalAuthentication

struct Failure: Error, CustomStringConvertible {
    let description: String
    init(_ message: String) { description = message }
}

struct Pair: Codable {
    let key: String
    let secret: String
}

// Only the public half of the device key is needed for enrollment.
struct Envelope: Codable {
    let deviceKey: Data
    let ephemeralPublic: Data
    let ciphertext: Data

    static func derive(_ shared: SharedSecret, _ name: String) -> SymmetricKey {
        shared.hkdfDerivedSymmetricKey(using: SHA256.self, salt: Data("touchvault-v1".utf8),
                                      sharedInfo: Data(name.utf8), outputByteCount: 32)
    }

    init(_ pair: Pair, for name: String) throws {
        var error: Unmanaged<CFError>?
        guard let acl = SecAccessControlCreateWithFlags(nil, kSecAttrAccessibleWhenUnlockedThisDeviceOnly,
                [.privateKeyUsage, .biometryCurrentSet], &error) else {
            throw Failure("Unable to configure Touch ID.")
        }
        let device = try SecureEnclave.P256.KeyAgreement.PrivateKey(accessControl: acl)
        let ephemeral = P256.KeyAgreement.PrivateKey()
        let shared = try ephemeral.sharedSecretFromKeyAgreement(with: device.publicKey)
        deviceKey = device.dataRepresentation
        ephemeralPublic = ephemeral.publicKey.x963Representation
        ciphertext = try AES.GCM.seal(JSONEncoder().encode(pair), using: Self.derive(shared, name)).combined!
    }

    func open(for name: String) throws -> Pair {
        let context = LAContext()
        context.localizedReason = "Unlock TouchVault credentials for \(name)"
        context.localizedFallbackTitle = ""
        defer { context.invalidate() }
        let device = try SecureEnclave.P256.KeyAgreement.PrivateKey(
            dataRepresentation: deviceKey, authenticationContext: context)
        let peer = try P256.KeyAgreement.PublicKey(x963Representation: ephemeralPublic)
        let shared = try device.sharedSecretFromKeyAgreement(with: peer)
        let data = try AES.GCM.open(AES.GCM.SealedBox(combined: ciphertext),
                                    using: Self.derive(shared, name))
        return try JSONDecoder().decode(Pair.self, from: data)
    }
}

enum Vault {
    static func query(_ name: String) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: "io.github.jkrenge.touchvault.v1",
         kSecAttrAccount as String: name]
    }

    static func check(_ status: OSStatus) throws {
        switch status {
        case errSecSuccess: return
        case errSecDuplicateItem: throw Failure("Already stored. Remove the existing entry before adding it again.")
        case errSecItemNotFound: throw Failure("No entry found. Use touchvault add first.")
        default: throw Failure("Keychain error \(status).")
        }
    }

    static func add(_ name: String, _ pair: Pair) throws {
        var item = query(name)
        item[kSecValueData as String] = try JSONEncoder().encode(Envelope(pair, for: name))
        try check(SecItemAdd(item as CFDictionary, nil))
    }

    static func load(_ name: String) throws -> Envelope {
        var request = query(name)
        request[kSecReturnData as String] = true
        var result: CFTypeRef?
        try check(SecItemCopyMatching(request as CFDictionary, &result))
        guard let data = result as? Data else { throw Failure("Invalid Keychain data.") }
        return try JSONDecoder().decode(Envelope.self, from: data)
    }

    static func remove(_ name: String) throws {
        try check(SecItemDelete(query(name) as CFDictionary))
    }
}
