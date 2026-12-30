# TouchVault

Use an API key pair in a local command on a Touch ID Mac. Each profile has a separate unlock window. No external dependencies or network service.

## Quick start

On macOS 13 or newer with Touch ID enrolled and current Xcode Command Line Tools, run `make install`. Ensure `~/.local/bin` is on your PATH.

```sh
touchvault add gong
touchvault unlock gong --ttl 24h
touchvault status gong
touchvault run gong -- python3 my_script.py
touchvault lock gong
```

Enter the access key and secret at the two hidden terminal prompts. Keep a recovery copy in your password manager. The command after `--` receives `GONG_ACCESS_KEY` and `GONG_ACCESS_KEY_SECRET` in its environment. The parent shell stays unchanged. A script using a different naming convention needs to read these names explicitly.

To check the integration without printing either value, run

```sh
touchvault run gong -- sh -c 'test -n "$GONG_ACCESS_KEY" && test -n "$GONG_ACCESS_KEY_SECRET" && echo Ready'
```

Profiles start with a lowercase letter and contain up to 32 lowercase ASCII letters, digits or underscores. The uppercase profile determines the variable prefix. Unlock defaults to 24 hours. Use a shorter duration such as `15m` or `2h` to limit exposure. Access never renews the timer. Lock before starting a new window.

To delete a local entry, run `touchvault remove gong` and type the profile name to confirm. Rotate or revoke the actual key separately in Gong. Removing the executable leaves Keychain entries intact.

## Security model

- Keychain holds an AES-GCM encrypted payload, an ephemeral public key and a device-bound Secure Enclave key representation. The private key operation uses the current biometric enrollment. Adding or removing fingerprints can permanently invalidate access. Re-enroll from your password manager if necessary.
- Unlock starts one local agent per profile. It decrypts once with Touch ID, disables core dumps and serves requests on a Unix socket in a private directory scoped to the user and login session. A continuous clock counts sleep toward the deadline. The agent exits on lock, expiry or a logout notification. Reboot discards the session. Locking the screen does **not** lock the profile.
- **Any process running as your user in the same session can retrieve an unlocked pair.** Only unlock while you trust local software. A child command and its descendants may copy, log or retain the credentials after lock. Avoid environment dumps, debug tracing and untrusted commands. The timeout limits new reads, not the lifetime of the remote API key.
- No plaintext credential file is created. Process memory is not guaranteed to be zeroized. The build is locally ad hoc signed. A rebuild may cause a macOS Keychain access prompt. Only approve binaries you trust.
- Network routing and IP restrictions are independent of this tool.

## Verification

`make test` runs CLI and agent tests with simulated credentials. `make test-keychain` stores and reads an encrypted dummy item on the real device. `make test-touchid` also asks for Touch ID and verifies decryption. The Keychain tests remove their temporary entry on normal exit.
