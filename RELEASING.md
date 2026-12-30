# Release checklist

1. Review the source, policy defaults and threat model. Update the CLI version, formula tag and version. Lock sessions with the old binary before changing it.
2. Run `make test test-keychain test-touchid` on the target Mac. Use dummy data only. Confirm cancellation fails closed, incorrect input does not create a grant and the prompt states the profile and duration.
3. With a disposable profile, verify actual screen lock, sleep, wake, logout and fast user switching. Verify another login session cannot retrieve the cached pair. Test lock during unlock, stale sockets, duplicate unlocks, removal and an upgrade from the previous build. Simulated tests do not replace these desktop checks.
4. For a local ad hoc build run `make package`. For a Developer ID release, explicitly set `TOUCHVAULT_SIGN_IDENTITY` to a personal Developer ID Application identity and `TOUCHVAULT_NOTARY_PROFILE` to an existing notarytool Keychain profile. Run `make package` to sign with a timestamp and submit the archive to Apple. Check the accepted result before publishing. The zip is not stapled. Never commit signing material or notary credentials.
5. Verify the downloaded zip with `shasum -a 256 -c FILE.zip.sha256`, extract into a clean directory and run `codesign --verify --strict touchvault`. Compare the checksum to a trusted record. A checksum distributed alongside the binary alone does not prove publisher identity.
6. Confirm the intended repository visibility and exact commit before tagging. Test the tagged Homebrew source installation. Document architecture, signing status, test limitations and migration steps in the release notes.

Before public distribution, review the entire Git history. Once public, enable private vulnerability reporting in GitHub security settings and verify the report link in SECURITY.md.
