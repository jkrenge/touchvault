#!/bin/bash
# Real desktop events with dummy in-memory pairs. The user initiates the event.
set -euo pipefail
mkdir -p .build/tests
cli=.build/tests/desktop
swiftc -target "${TARGET:-$(uname -m)-apple-macosx13.0}" -D FIXTURE -D LIVE_DESKTOP \
  -import-objc-header Sources/Audit.h Sources/{main,Agent,Vault,Credential,Peer,Policy,Lifetime,Skill}.swift \
  Tests/Fixture.swift -lbsm -o "$cli"
codesign -f -s - --options runtime "$cli"
normal="desktop_$$"
keep="keep_$$"
cleanup() {
    "$cli" lock "$normal" >/dev/null || true
    "$cli" lock "$keep" >/dev/null || true
}
trap cleanup EXIT
"$cli" unlock "$normal" --ttl 10m
"$cli" unlock "$keep" --ttl 10m --keep-on-screen-lock
"$cli" run "$normal" -- /usr/bin/true
"$cli" run "$keep" -- /usr/bin/true
echo "Lock and unlock the Mac, sleep and wake, or switch users and return within 10 minutes."
echo "For a separate SSH check before the event, expect refusal from:"
echo "$PWD/$cli run $normal -- /usr/bin/true"
read -r -p "Press Return after the desktop event. "
test "$("$cli" status "$normal")" = locked
if "$cli" run "$normal" -- /usr/bin/true; then exit 1; fi
"$cli" run "$keep" -- /usr/bin/true
echo "Default grant ended and the explicit override survived."
