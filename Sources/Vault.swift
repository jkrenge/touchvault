import CryptoKit
import Foundation
import LocalAuthentication

struct Failure: Error, CustomStringConvertible {
    let description: String
    init(_ message: String) { description = message }
}

// Only the public half of the device key is needed for enrollment.
struct Envelope: Codable {
    let version: Int?
    let mapping: Mapping?
    let deviceKey: Data
    let ephemeralPublic: Data
    let ciphertext: Data

    static func derive(_ shared: SharedSecret, _ name: String) -> SymmetricKey {
        shared.hkdfDerivedSymmetricKey(using: SHA256.self, salt: Data("touchvault-v1".utf8),
                                      sharedInfo: Data(name.utf8), outputByteCount: 32)
    }

    init(_ credential: Credential, for name: String) throws {
        _ = try credential.bindings()
        var error: Unmanaged<CFError>?
        guard let acl = SecAccessControlCreateWithFlags(nil, kSecAttrAccessibleWhenUnlockedThisDeviceOnly,
                [.privateKeyUsage, .biometryCurrentSet], &error) else {
            throw Failure("Unable to configure Touch ID.")
        }
        let device = try SecureEnclave.P256.KeyAgreement.PrivateKey(accessControl: acl)
        let ephemeral = P256.KeyAgreement.PrivateKey()
        let shared = try ephemeral.sharedSecretFromKeyAgreement(with: device.publicKey)
        mapping = credential.mapping == .defaults(name) ? nil : credential.mapping
        version = mapping == nil ? 1 : 2
        deviceKey = device.dataRepresentation
        ephemeralPublic = ephemeral.publicKey.x963Representation
        ciphertext = try AES.GCM.seal(JSONEncoder().encode(credential.values),
                                      using: Self.derive(shared, name),
                                      authenticating: mapping?.associatedData ?? Data()).combined!
    }

    func metadata(for name: String) throws -> Mapping {
        // Early builds wrote this same format with no version field.
        guard (version ?? 1) == (mapping == nil ? 1 : 2), ephemeralPublic.count == 65, !deviceKey.isEmpty,
              ciphertext.count >= 28, ciphertext.count < 65536 else {
            throw Failure("Unsupported or malformed Keychain entry.")
        }
        let result = mapping ?? .defaults(name)
        try result.validate()
        return result
    }

    func open(for name: String, reason: String = "Verify TouchVault test credentials") throws -> Credential {
        let fields = try metadata(for: name)
        let context = LAContext()
        context.localizedReason = reason
        context.localizedFallbackTitle = ""
        context.touchIDAuthenticationAllowableReuseDuration = 0
        defer { context.invalidate() }
        // Require biometrics independently of the stored key's access control.
        let done = DispatchSemaphore(value: 0)
        final class Approval: @unchecked Sendable { var granted = false }
        let result = Approval()
        context.evaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, localizedReason: reason) { ok, _ in
            result.granted = ok
            done.signal()
        }
        guard done.wait(timeout: .now() + 90) == .success, result.granted else {
            throw Failure("Touch ID cancelled, failed or unavailable.")
        }
        let device = try SecureEnclave.P256.KeyAgreement.PrivateKey(
            dataRepresentation: deviceKey, authenticationContext: context)
        let peer = try P256.KeyAgreement.PublicKey(x963Representation: ephemeralPublic)
        let shared = try device.sharedSecretFromKeyAgreement(with: peer)
        let data = try AES.GCM.open(AES.GCM.SealedBox(combined: ciphertext),
                                    using: Self.derive(shared, name),
                                    authenticating: mapping?.associatedData ?? Data())
        let credential = Credential(mapping: fields, values: try JSONDecoder().decode(Values.self, from: data))
        _ = try credential.bindings()
        return credential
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

    static func add(_ name: String, _ credential: Credential) throws {
        var item = query(name)
        item[kSecValueData as String] = try JSONEncoder().encode(Envelope(credential, for: name))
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
