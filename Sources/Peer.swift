import Security
import Foundation
import Darwin

enum Peer {
    static func localSession() throws -> SecuritySessionId {
        var id: SecuritySessionId = 0
        guard SessionGetInfo(callerSecuritySession, &id, nil) == 0 else {
            throw Failure("Cannot identify login session.")
        }
        return id
    }

    static func hash(_ code: SecCode) throws -> Data {
        var attributes: CFDictionary?
        var binary: SecStaticCode?
        guard SecCodeCheckValidity(code, [], nil) == errSecSuccess,
              SecCodeCopyStaticCode(code, [], &binary) == errSecSuccess, let binary,
              SecCodeCopySigningInformation(binary, [], &attributes) == errSecSuccess,
              let info = attributes as? [String: Any],
              let hash = info[kSecCodeInfoUnique as String] as? Data, !hash.isEmpty
        else { throw Failure("Cannot verify TouchVault signature.") }
        return hash
    }

    static func requireSession(_ peer: SecuritySessionId, local: SecuritySessionId) throws {
        guard peer == local else { throw Failure("Unlock belongs to another login session.") }
    }

    // Agent.secure verifies the peer UID for every operation. Only reads
    // require the same executable and audit session, so upgrades can revoke.
    static func authorize(_ fd: Int32, command: UInt8) throws {
        guard command == Agent.get else { return }
        var token = audit_token_t()
        var size = socklen_t(MemoryLayout.size(ofValue: token))
        guard getsockopt(fd, SOL_LOCAL, LOCAL_PEERTOKEN, &token, &size) == 0,
              size == MemoryLayout.size(ofValue: token), audit_token_to_euid(token) == getuid()
        else { throw Failure("Cannot verify local peer.") }
        try requireSession(SecuritySessionId(bitPattern: audit_token_to_asid(token)), local: localSession())
        let attributes = [kSecGuestAttributeAudit as String: withUnsafeBytes(of: token) { Data($0) }]
        var guest: SecCode?
        var me: SecCode?
        guard SecCodeCopyGuestWithAttributes(nil, attributes as CFDictionary, [], &guest) == errSecSuccess,
              SecCodeCopySelf([], &me) == errSecSuccess, let guest, let me,
              try Self.hash(guest) == Self.hash(me)
        else { throw Failure("Peer binary mismatch. Lock the profile and unlock again with this build.") }
    }
}
