# TouchVault

Use Touch ID to give a command temporary access to an API key pair on macOS. Store the pair once in Keychain, then approve each command individually or unlock one profile for a limited time.

Requires a Touch ID Mac with enrolled fingerprints, an active desktop session and a Secure Enclave. Target macOS 13 or later with current Xcode tools. Built and tested on Apple silicon.

## Install

Clone the repository and build from its root.

```sh
make install
touchvault --version
```

Include `~/.local/bin` in PATH. For Homebrew, use the repository as a tap.

```sh
brew tap jkrenge/touchvault https://github.com/jkrenge/touchvault.git
# On Homebrew versions that require tap approval, review the formula first.
brew trust --formula jkrenge/touchvault/touchvault
brew install --build-from-source jkrenge/touchvault/touchvault
```

The formula builds the pinned release commit over HTTPS. Skip the trust command on older Homebrew versions without it. Use one installation at a time. Run `touchvault lock --all` **before upgrading**. For pre-1.0 builds, lock each profile with the old binary before switching. The Keychain format is backwards readable by 1.0. No re-enrollment is required for a normal upgrade. Keychain may ask you to approve a rebuilt executable. Check its origin first.

## First use

```sh
touchvault add example
touchvault run example --once -- python3 my_script.py
```

Enter the access key and secret at the hidden terminal prompts. Keep a recovery copy in your password manager. The child receives `EXAMPLE_ACCESS_KEY` and `EXAMPLE_ACCESS_KEY_SECRET`. The parent shell stays unchanged. Other processes running as your user, even in another login session, can usually read the child's environment. **Use `--delivery fd` for sensitive keys** when the receiving program supports it. Profile names start with a lowercase letter and can contain up to 32 lowercase ASCII letters, digits or underscores.

Use `--once` to limit access to one invocation. The prompt names the executable, which may be an interpreter or shell. It requires a fresh biometric approval, leaves no cached grant, and refuses to run while that profile is already unlocked. A command can still save what it receives.

## Reuse a session

```sh
touchvault unlock example --ttl 30m
touchvault run example -- sh -c 'test -n "$EXAMPLE_ACCESS_KEY_SECRET" && echo Ready'
touchvault status example
touchvault status
touchvault lock example
touchvault lock --all
```

The default is one hour. Durations range from `1s` to `24h` with s, m or h suffixes. Usage never extends the deadline. Screen lock and sleep end the session by default. To deliberately keep a session through screen lock, sleep and fast user switching, use `touchvault unlock example --ttl 24h --keep-on-screen-lock`. Sleep time counts toward expiry in either mode. Status without a name lists active sessions. Unknown and inactive profiles both report locked.

`touchvault remove example` asks you to type the profile name, ends its session and deletes the local entry. Rotate or revoke the API key separately with the provider. A local lock cannot recall credentials already given to a process.

## File descriptor delivery

Use `--delivery fd` to keep credential values out of the child's environment. The child gets the descriptor number in `TOUCHVAULT_FD`. Read a single JSON object to EOF and close the descriptor before launching other processes.

```sh
touchvault run example --once --delivery fd -- python3 my_script.py
```

```python
import json
import os

with os.fdopen(int(os.environ.pop("TOUCHVAULT_FD"))) as stream:
    pair = json.load(stream)
# Use pair["key"] and pair["secret"] without printing them.
```

## AI coding agents

An agent that can run shell commands as you can also call TouchVault while a profile is unlocked. Prefer a scoped API key and a reviewed script invoked with `--once --delivery fd`. Check the script and arguments before approving an interpreter such as Python. Avoid commands that dump the environment or log credentials into chat or tool output. Run `touchvault lock --all` when finished.

## Optional per-profile settings

Save JSON in `~/.config/touchvault/policies.json` with mode 600. No credentials belong in this file.

```json
{
  "example": {"defaultTTL": "15m", "maxTTL": "2h", "allowKeep": false},
  "sensitive": {"onceOnly": true, "requireFD": true}
}
```

Omitted settings use the defaults above. An omitted default TTL is capped at maxTTL. A profile with requireFD needs an explicit `--delivery fd`. Lock existing sessions before changing policy. Settings are guardrails for your own CLI usage. Your account can edit them.

## Security and testing

**Any software acting as you in the unlocked login session can invoke the genuine CLI to access the pair.** Only unlock around software you trust. Prefer `--once` when running automation. See [the security model](SECURITY.md) for the remaining limits, release verification and vulnerability reporting.

- `make test` checks the command and agent with isolated, fake credentials.
- `make test-desktop` uses dummy data and waits for you to lock, sleep or switch users and return. It never initiates the event.
- `make test-keychain` creates and removes a dummy Keychain item.
- `make test-touchid` also requests a real fingerprint to decrypt the legacy format.
- `make package` produces a locally signed zip and a SHA-256 checksum in `.build`.

[Release checklist](RELEASING.md) · [MIT license](LICENSE)
