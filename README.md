# TouchVault

Use Touch ID to give a command temporary access to a single token or API key pair on macOS. Store the credential once in Keychain, then approve each command individually or unlock one profile for a limited time.

[Latest release](https://github.com/jkrenge/touchvault/releases/latest) · [MIT license](LICENSE) · [Security model](SECURITY.md) · [Contributing](CONTRIBUTING.md)

```sh
touchvault add example
touchvault run example --once -- sh -c 'test -n "$EXAMPLE_ACCESS_KEY_SECRET" && echo Ready'
```

The first command asks for a key and secret without echoing them. The second prompts for Touch ID and checks that the child received the secret without printing it. Use dummy values to try it. Run `touchvault remove example` to delete the local entry.

**Requirements** — macOS 13 or later, a Secure Enclave, enrolled Touch ID and an active desktop session. Tested on Apple silicon. Building from source requires current Xcode tools.

## Install

Build from source with the commands below. The [Apple silicon release archives](https://github.com/jkrenge/touchvault/releases) are ad hoc signed and have no Apple notarization. See the [verification instructions](RELEASING.md) before using a download.

```sh
git clone https://github.com/jkrenge/touchvault.git
cd touchvault
make install
export PATH="$HOME/.local/bin:$PATH"
touchvault --version
```

Keep `~/.local/bin` on PATH in new shells. For Homebrew, use the repository as a tap.

```sh
brew tap jkrenge/touchvault https://github.com/jkrenge/touchvault.git
# On Homebrew versions that require tap approval, review the formula first.
brew trust --formula jkrenge/touchvault/touchvault
brew install --build-from-source jkrenge/touchvault/touchvault
```

The formula builds the pinned release commit over HTTPS. Skip the trust command on older Homebrew versions without it. Use one installation at a time. Run `touchvault lock --all` **before upgrading**. For pre-1.0 builds, lock each profile with the old binary before switching. TouchVault 1.1 reads existing profiles without rewriting them or asking you to re-enroll. Default key pairs still use the 1.0 format. Custom mappings and tokens require 1.1 or later. Keychain may ask you to approve a rebuilt executable. Check its origin first.

## Use a key in a script

```sh
touchvault add example
touchvault run example --once -- python3 my_script.py
```

Enter the access key and secret at the hidden terminal prompts. Keep a recovery copy in your password manager. The child receives `EXAMPLE_ACCESS_KEY` and `EXAMPLE_ACCESS_KEY_SECRET`. The parent shell stays unchanged. Other processes running as your user, even in another login session, can usually read the child's environment. **Use `--delivery fd` for sensitive keys** when the receiving program supports it. Profile names start with a lowercase letter and can contain up to 32 lowercase ASCII letters, digits or underscores.

Use `--once` to limit access to one invocation. The prompt names the executable, which may be an interpreter or shell. It requires a fresh biometric approval, leaves no cached grant, and refuses to run while that profile is already unlocked. A command can still save what it receives.

## Choose environment variable names

Use the names that your script or CLI expects. These flags take **names only**. Enter values at the hidden prompts.

| Profile | Command | Variables the child receives |
|---|---|---|
| Default pair | `touchvault add example` | `EXAMPLE_ACCESS_KEY`, `EXAMPLE_ACCESS_KEY_SECRET` |
| Custom pair | `touchvault add api --key-env CLIENT_ID --secret-env CLIENT_SECRET` | `CLIENT_ID`, `CLIENT_SECRET` |
| Token | `touchvault add github --token-env GH_TOKEN` | `GH_TOKEN` |

For a pair, either flag can be omitted. Each omitted name keeps its original profile-based default. A token needs just one hidden value and cannot be combined with pair flags. Names are case-sensitive, start with an ASCII letter or underscore and may contain digits after the first character. The maximum is 255 characters. Duplicate names, `TOUCHVAULT_FD` and common process controls such as `PATH` and `HOME` are rejected.

Inspect an existing mapping, even while locked, without displaying the values or starting an unlock session.

```sh
touchvault describe api
```

```text
Profile:     api
Access key:  CLIENT_ID
Secret:      CLIENT_SECRET
Status:      Locked
```

Check the names against the receiving program's documentation. To test a token without printing it, use a dummy value with this command.

```sh
touchvault run github --once -- sh -c 'test -n "$GH_TOKEN" && echo Ready'
```

Adding an existing name fails safely. Try a new profile name before removing an old entry. Keep your recovery copy because TouchVault has no command to reveal saved values.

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

Use `--delivery fd` to keep credential values out of the child's environment. The child gets the descriptor number in `TOUCHVAULT_FD`. Read a single JSON object to EOF and close the descriptor before launching other processes. Pairs use `key` and `secret` even with custom names. Tokens use a single `token` field. The CLI removes the mapped variables from the child environment in this mode.

```sh
touchvault run example --once --delivery fd -- python3 my_script.py
```

```python
import json
import os

with os.fdopen(int(os.environ.pop("TOUCHVAULT_FD"))) as stream:
    credential = json.load(stream)
# Read credential["key"] and credential["secret"] for pairs,
# or credential["token"] for a single token.
```

## AI coding agents

**On a new Mac, copy this prompt into your coding agent.**

```text
Install the TouchVault skill for yourself on this Mac, for my user account.
If the CLI is missing or lacks the skill command, follow the installation
instructions at https://github.com/jkrenge/touchvault#install.

Run `touchvault skill` to preview the instructions. Install only your own skill:
- Codex: run `touchvault skill install codex`.
- Claude Code: run `touchvault skill install claude`.
- Other agents: if you support SKILL.md, save the preview unchanged as
  touchvault/SKILL.md in your user-level skills directory. If you don't
  support it, tell me instead of changing unrelated settings.

Preserve existing edits. Verify the installed file against `touchvault skill`,
then tell me how to invoke it and whether I need a new session.
Do not request, read, create or unlock any credentials.
```

Install the bundled skill for [Codex](https://developers.openai.com/codex/skills/) and [Claude Code](https://code.claude.com/docs/en/skills). Use either name alone to install for just that agent. The installer writes only a Markdown file for each agent and preserves existing edits.

```sh
touchvault skill                          # Preview the instructions
touchvault skill install codex claude    # Install for your user
# Add --project to install in the current project instead.
# Start a new agent session and ask:
# Codex:       $touchvault Check the variable names for my example profile.
# Claude Code: /touchvault Check the variable names for my example profile.
```

The skill grants no access by itself. An agent that can run shell commands as you can use an unlocked profile. Prefer a scoped key and `--once` with a reviewed command. [Read the security model](SECURITY.md).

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

**Any software acting as you in the unlocked login session can invoke the genuine CLI to access the credential.** Only unlock around software you trust. Prefer `--once` when running automation. See [the security model](SECURITY.md) for the remaining limits and [report vulnerabilities privately](https://github.com/jkrenge/touchvault/security/advisories/new).

- `make test` checks the command and agent with isolated, fake credentials.
- `make test-desktop` uses dummy data and waits for you to lock, sleep or switch users and return. It never initiates the event.
- `make test-keychain` creates and removes a dummy Keychain item.
- `make test-touchid` requests biometric approval for the legacy pair, token and custom pair fixtures.
- `make package` produces a locally signed zip and a SHA-256 checksum in `.build`.

[Release checklist](RELEASING.md) · [MIT license](LICENSE)
