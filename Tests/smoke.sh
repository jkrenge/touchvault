#!/bin/bash
set -euo pipefail
mkdir -p .build/tests
swiftc Sources/{main,Agent,Vault}.swift Tests/Fixture.swift -o .build/tests/cli
cli=.build/tests/cli
name="test_$$"
trap '"$cli" lock "$name" >/dev/null || true' EXIT
reject() {
    if "$@" >/dev/null 2>&1; then echo "Unexpected success: $*"; exit 1; fi
}
reject "$cli" status '../bad'
reject "$cli" unlock "$name" --ttl 25h
reject "$cli" unlock "$name" --ttl 0s
reject "$cli" run "$name" -- true
"$cli" unlock "$name" --ttl 24h
"$cli" status "$name" | grep '^unlocked'
reject "$cli" unlock "$name"
reject "$cli" run "${name}_other" -- true
"$cli" run "$name" -- python3 -c '
import os,sys
prefix = sys.argv[1].upper()
assert os.environ[prefix+"_ACCESS_KEY"] == "sample-key"
assert os.environ[prefix+"_ACCESS_KEY_SECRET"] == "sample-secret"
assert sys.argv[2] == "two words"
' "$name" "two words"
rc=0
"$cli" run "$name" -- /bin/sh -c 'exit 42' || rc=$?
test "$rc" = 42
"$cli" lock "$name"
reject "$cli" run "$name" -- true
"$cli" unlock "$name" --ttl 1s
sleep 1.3
test "$("$cli" status "$name")" = locked
reject "$cli" run "$name" -- true
echo "Session tests passed"
