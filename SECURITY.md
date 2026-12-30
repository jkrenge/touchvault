# TouchVault security model

## Reporting

[Report a vulnerability privately on GitHub](https://github.com/jkrenge/touchvault/security/advisories/new). Include the affected version, macOS version, impact and a minimal example using dummy data. Never include actual keys, Keychain exports or memory dumps. Please keep security reports out of public issues and pull requests.

Security fixes target the latest release. Check the [release notes](https://github.com/jkrenge/touchvault/releases) before reporting an issue on an older version.

## Boundary

TouchVault protects local storage and limits how long new reads are allowed after Touch ID approval. It assumes a trusted macOS installation, trusted build, trusted login account and trusted commands. It cannot isolate a malicious program running as you from a CLI that you are free to invoke. Use short sessions or one-time access and limit the scope and lifetime of the provider's key.

## Controls and limits

- Keychain stores encrypted data, a public key and a device-bound Secure Enclave key representation. AES-GCM authenticates the encrypted contents. Changing biometric enrollment can invalidate access. A fresh biometric policy check precedes the protected key operation. Whole-item replacement by an account that controls Keychain is outside the integrity guarantee. Keep a recovery copy.
- Profile names and environment variable names are metadata. Never put secret values in names or command-line flags. `describe` reads the mapping without decrypting the credentials. The mapping is authenticated during decryption. Only choose variables intended for credentials by the receiving program.
- Local builds use ad hoc hardened-runtime signatures. Both ends check the peer user ID. Only credential reads require the owning audit session and matching code hashes on both ends. Other processes under your account can request status or lock, even from a different login session or a replacement binary. Lock checks the profile lease after acknowledgement. Build identity does not authenticate the parent process, its arguments, or the program receiving the credential.
- Each profile has one agent in a private per-user temporary directory. Enrollment, session creation, one-time approval and deletion share a gate. Lock works independently, so a pending approval for one profile cannot block revoking another. Locking does not cancel outstanding Touch ID prompts. Cancel them and retry if a profile reports an unconfirmed lock. A missing endpoint with a busy lease is an error. If revocation is uncertain, check the agent or restart the Mac. Revoke the provider key if exposure is possible.
- Agents check a continuous deadline and desktop state. They listen for logout, sleep and screen-lock events. Some session dictionary fields and screen-lock notifications depend on macOS behavior and can change. Lock explicitly before leaving the Mac when assurance matters. The override allows continued background access during lock, sleep and fast user switching up to the deadline.
- A granted process can retain or copy secrets. Other processes running as the same user, including in another login session, can usually read the child’s environment. Descendants and logs may also expose it. Prefer `--delivery fd` for sensitive keys. File descriptors can be inherited too. Close them promptly. Process memory is not guaranteed to be zeroized. The CLI disables core dumps, including for an executed command. No remote key rotation, cloud sync or network filtering is performed by this tool.

## Recovering a 1.0.0 session

The 1.0.0 agent also checks the code hash for lock requests. Lock before upgrading. If the executable has already been replaced and lock fails, review `pgrep -u "$(id -u)" -fl 'touchvault _serve'`. To terminate all matching agents owned by you, use `pkill -u "$(id -u)" -f 'touchvault _serve'`. This user-scoped form of `pkill -f 'touchvault _serve'` avoids targeting other accounts. Verify with `touchvault status`. This does not revoke copies already issued.
