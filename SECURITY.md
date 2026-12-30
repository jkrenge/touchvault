# TouchVault security model

## Boundary

TouchVault protects local storage and limits how long new reads are allowed after Touch ID approval. It assumes a trusted macOS installation, trusted build, trusted login account and trusted commands. It cannot isolate a malicious program running as you from a CLI that you are free to invoke. Use short sessions or one-time access and limit the scope and lifetime of the provider's key.

## Controls and limits

- Keychain stores encrypted data, a public key and a device-bound Secure Enclave key representation. AES-GCM authenticates the encrypted contents. Changing biometric enrollment can invalidate access. A fresh biometric policy check precedes the protected key operation. Whole-item replacement by an account that controls Keychain is outside the integrity guarantee. Keep a recovery copy.
- Local builds use ad hoc hardened-runtime signatures. Both ends check peer credentials and matching code hashes. Credential reads also require the owning audit session. Local status and lock can be requested by the same build from other sessions of the account. Build identity does not authenticate the parent process, its arguments, or the program receiving the pair.
- Each profile has one agent in a private per-user temporary directory. Credential mutations and session creation are serialized. A missing endpoint with a busy lease is an error. If you cannot verify revocation, use the original binary to lock, or restart the Mac. Revoke the provider key if exposure is possible.
- Agents check a continuous deadline and desktop state. They listen for logout, sleep and screen-lock events. Some session dictionary fields and screen-lock notifications depend on macOS behavior and can change. Lock explicitly before leaving the Mac when assurance matters. The override allows continued background access during lock and sleep up to the deadline.
- A granted process can retain or copy secrets. Environment values may appear in logs or descendants. File descriptors can be inherited too. Close them promptly. Process memory is not guaranteed to be zeroized. The CLI disables core dumps, including for an executed command. No remote key rotation, cloud sync or network filtering is performed by this tool.

## Reporting

Report suspected issues privately to the repository owner with the affected version, OS, impact and a minimal example using dummy data. Never include actual keys, Keychain exports or memory dumps. Avoid public issues containing sensitive details.
