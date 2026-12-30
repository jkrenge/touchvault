# Contributing to TouchVault

For a suspected vulnerability, [report it privately](https://github.com/jkrenge/touchvault/security/advisories/new). For bugs and feature ideas, [open an issue](https://github.com/jkrenge/touchvault/issues/new/choose). Include the TouchVault version, macOS version and a small example that uses dummy credentials.

## Local checks

On a Mac with current Xcode tools, run `make test`. It builds the CLI and runs isolated tests with fake credentials. Skip installation if you just want to test a change.

For changes to biometric approval or session lifetime, see the [manual checks](RELEASING.md). Only run Keychain tests in a trusted checkout. Never share actual credentials, terminal environment dumps or Keychain exports.

## Pull requests

Explain the user-visible behavior, include a regression test where practical and list the checks you ran. Describe any changes to the [security model](SECURITY.md). Leave generated binaries, signing material and local configuration out of Git.
